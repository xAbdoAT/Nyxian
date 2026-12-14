/*
 SPDX-License-Identifier: LicenseRef-EPSL-1.1

 Copyright (C) 2025 - 2026 emexlab

 This file is part of Nyxian.
*/

import Foundation

enum NXJailbreakType: String {
    case roothide
    case rootless
    case rootful
    case trollstore
    case jailed

    var displayName: String {
        switch self {
        case .roothide: return "RootHide Jailbreak"
        case .rootless: return "Rootless Jailbreak"
        case .rootful: return "Rootful Jailbreak"
        case .trollstore: return "TrollStore (Jailed)"
        case .jailed: return "Sideload / Cert (Jailed)"
        }
    }
}

@objcMembers
final class NXJailbreakEnvironment: NSObject {
    static let shared = NXJailbreakEnvironment()
    static let daemonLabel = "com.nyxian.mcpd"

    let type: NXJailbreakType
    let rootPrefix: String?
    let launchDaemonsDir: String?
    let launchctlPath: String?
    let shellPath: String?

    var isJailbroken: Bool {
        switch type {
        case .roothide, .rootless, .rootful:
            return true
        case .trollstore, .jailed:
            return false
        }
    }

    var displayName: String { type.displayName }

    var pathEnv: String {
        var dirs: [String] = []
        if let root = rootPrefix {
            if root == "/" {
                dirs.append(contentsOf: ["/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"])
            } else {
                dirs.append(contentsOf: ["\(root)/usr/bin", "\(root)/bin", "\(root)/usr/sbin", "\(root)/sbin"])
            }
        }
        dirs.append(contentsOf: ["/var/jb/usr/bin", "/var/jb/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"])
        var seen = Set<String>()
        let unique = dirs.filter { seen.insert($0).inserted }
        return "PATH=" + unique.joined(separator: ":")
    }

    var capabilities: [String] {
        var caps = ["background_keep_alive"]
        if NXTrollStoreSupport.isTrollStoreAvailable() {
            caps.append("trollstore_install")
        }
        if isJailbroken {
            caps.append(contentsOf: ["headless_daemon", "root_shell", "respring", "uicache"])
        }
        return caps
    }

    var daemonPlistPath: String? {
        guard let dir = launchDaemonsDir else { return nil }
        return (dir as NSString).appendingPathComponent("\(Self.daemonLabel).plist")
    }

    var isHeadlessDaemonInstalled: Bool {
        guard let path = daemonPlistPath else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    private override init() {
        let fm = FileManager.default

        // 1. RootHide: /var/containers/Bundle/Application/.jbroot-<HEX>
        var detectedType: NXJailbreakType?
        var detectedRoot: String?
        let bundleRoot = "/var/containers/Bundle/Application"
        if let entries = try? fm.contentsOfDirectory(atPath: bundleRoot) {
            for entry in entries where entry.hasPrefix(".jbroot-") {
                let candidate = "\(bundleRoot)/\(entry)"
                if fm.isExecutableFile(atPath: "\(candidate)/bin/sh")
                    || fm.isExecutableFile(atPath: "\(candidate)/usr/bin/sh")
                    || fm.fileExists(atPath: "\(candidate)/usr/bin/dpkg") {
                    detectedType = .roothide
                    detectedRoot = candidate
                    break
                }
            }
        }

        // 2. Rootless: /var/jb
        if detectedType == nil {
            if fm.isExecutableFile(atPath: "/var/jb/bin/sh")
                || fm.isExecutableFile(atPath: "/var/jb/usr/bin/sh")
                || fm.fileExists(atPath: "/var/jb/Library/LaunchDaemons") {
                detectedType = .rootless
                detectedRoot = "/var/jb"
            }
        }

        // 3. Rootful: /bin/sh + /Library/LaunchDaemons (neither exists on jailed iOS 17+)
        if detectedType == nil {
            if fm.isExecutableFile(atPath: "/bin/sh") && fm.fileExists(atPath: "/Library/LaunchDaemons") {
                detectedType = .rootful
                detectedRoot = "/"
            }
        }

        // 4. TrollStore or Jailed Cert
        if let jbType = detectedType, let root = detectedRoot {
            self.type = jbType
            self.rootPrefix = root
            let daemons = (root == "/") ? "/Library/LaunchDaemons" : "\(root)/Library/LaunchDaemons"
            self.launchDaemonsDir = daemons

            let shellCandidates = (root == "/")
                ? ["/bin/sh", "/usr/bin/sh"]
                : ["\(root)/bin/sh", "\(root)/usr/bin/sh", "/var/jb/bin/sh", "/bin/sh"]
            self.shellPath = shellCandidates.first { fm.isExecutableFile(atPath: $0) }

            let lctlCandidates = (root == "/")
                ? ["/bin/launchctl", "/sbin/launchctl", "/usr/bin/launchctl"]
                : ["\(root)/bin/launchctl", "\(root)/sbin/launchctl", "\(root)/usr/bin/launchctl", "/var/jb/bin/launchctl", "/bin/launchctl"]
            self.launchctlPath = lctlCandidates.first { fm.isExecutableFile(atPath: $0) }
        } else {
            self.type = NXTrollStoreSupport.isTrollStoreAvailable() ? .trollstore : .jailed
            self.rootPrefix = nil
            self.launchDaemonsDir = nil
            self.launchctlPath = nil
            self.shellPath = nil
        }

        super.init()
    }

    func runShell(_ command: String) -> (exitCode: Int32, output: String) {
        guard let shell = shellPath else {
            return (-1, "No executable shell found on device (requires jailbreak)")
        }
        return runBinary(shell, args: ["-c", command])
    }

    func runBinary(_ path: String, args: [String]) -> (exitCode: Int32, output: String) {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return (-1, "pipe() failed") }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[0])
        posix_spawn_file_actions_addclose(&actions, fds[1])

        var cEnv: [UnsafeMutablePointer<CChar>?] = [strdup(pathEnv), nil]
        let fullArgs = [path] + args
        var cArgs: [UnsafeMutablePointer<CChar>?] = fullArgs.map { strdup($0) }
        cArgs.append(nil)
        defer {
            cArgs.forEach { if let p = $0 { free(p) } }
            cEnv.forEach { if let p = $0 { free(p) } }
            posix_spawn_file_actions_destroy(&actions)
        }

        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &actions, nil, &cArgs, &cEnv)
        close(fds[1])
        guard rc == 0 else {
            close(fds[0])
            return (rc, "posix_spawn failed (\(rc))")
        }

        var output = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fds[0], &buf, buf.count)
            if n > 0 { output.append(buf, count: n) } else { break }
        }
        close(fds[0])

        var status: Int32 = 0
        waitpid(pid, &status, 0)
        let exitCode = ((status & 0xFF00) >> 8)
        let text = String(data: output, encoding: .utf8) ?? ""
        return (exitCode, text)
    }

    func runShellAsRoot(_ command: String) -> (exitCode: Int32, output: String) {
        guard let shell = shellPath else {
            return (-1, "No executable shell found on device (requires jailbreak)")
        }
        var out: NSString? = nil
        let wrapped = "export \(pathEnv); \(command)"
        let rc = NXTrollStoreSupport.spawnRootBinary(shell, arguments: ["-c", wrapped], output: &out)
        return (rc, (out as String?) ?? "")
    }

    func installAndStartHeadlessDaemon(executablePath: String, dataDirPath: String) -> (ok: Bool, message: String) {
        guard isJailbroken, let daemonsDir = launchDaemonsDir, let plistPath = daemonPlistPath else {
            return (false, "Headless LaunchDaemon requires a Rootful, Rootless, or RootHide jailbreak.")
        }

        let shell = shellPath ?? "/bin/sh"
        let safeExec = executablePath.replacingOccurrences(of: "'", with: "'\\''")
        let safeData = dataDirPath.replacingOccurrences(of: "'", with: "'\\''")
        let launchCmd = "exec '\(safeExec)' --mcp-headless --data-dir '\(safeData)' >> '\(safeData)/mcp-daemon.log' 2>&1"

        let plist: [String: Any] = [
            "Label": Self.daemonLabel,
            "ProgramArguments": [shell, "-c", launchCmd],
            "RunAtLoad": true,
            "KeepAlive": true,
            "UserName": "root"
        ]

        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
              let xml = String(data: data, encoding: .utf8) else {
            return (false, "Failed to serialize LaunchDaemon plist.")
        }

        let tmpPlist = (NSTemporaryDirectory() as NSString).appendingPathComponent("\(Self.daemonLabel).plist")
        do {
            try xml.write(toFile: tmpPlist, atomically: true, encoding: .utf8)
        } catch {
            return (false, error.localizedDescription)
        }

        let lctl = launchctlPath ?? "launchctl"
        let cmd = """
        mkdir -p "\(daemonsDir)" && \
        cp "\(tmpPlist)" "\(plistPath)" && \
        chmod 644 "\(plistPath)" && \
        chown 0:0 "\(plistPath)" && \
        ("\(lctl)" unload -w "\(plistPath)" 2>/dev/null || true) && \
        "\(lctl)" load -w "\(plistPath)"
        """
        let res = runShellAsRoot(cmd)
        try? FileManager.default.removeItem(atPath: tmpPlist)
        if res.exitCode == 0 {
            return (true, "Installed & loaded \(plistPath)")
        }
        return (false, "launchctl failed (\(res.exitCode)): \(res.output)")
    }

    func stopAndRemoveHeadlessDaemon() -> (ok: Bool, message: String) {
        guard let plistPath = daemonPlistPath else {
            return (false, "No LaunchDaemons directory detected.")
        }
        let lctl = launchctlPath ?? "launchctl"
        let cmd = "(\"\(lctl)\" unload -w \"\(plistPath)\" 2>/dev/null || true); rm -f \"\(plistPath)\""
        let res = runShellAsRoot(cmd)
        if res.exitCode == 0 {
            return (true, "Unloaded & removed \(plistPath)")
        }
        return (false, res.output.isEmpty ? "Failed to unload daemon" : res.output)
    }

    func respring() -> (exitCode: Int32, output: String) {
        guard isJailbroken else {
            return (-1, "Respring requires a jailbreak.")
        }
        return runShellAsRoot("command -v sbreload >/dev/null 2>&1 && sbreload || killall -9 SpringBoard")
    }
}
