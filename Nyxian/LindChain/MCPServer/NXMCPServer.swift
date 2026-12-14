/*
 SPDX-License-Identifier: LicenseRef-EPSL-1.1

 Copyright (C) 2025 - 2026 emexlab

 This file is part of Nyxian.
*/

import AVFoundation
import Foundation
import Network
import Security
import UIKit

@objc(NXMCPServer)
@objcMembers
final class NXMCPServer: NSObject {
    static let shared = NXMCPServer()

    static let enabledKey = "NXMCPEnabled"
    static let portKey = "NXMCPPort"
    static let tokenKey = "NXMCPToken"
    static let keepAwakeKey = "NXMCPKeepAwake"
    static let backgroundKeepAliveKey = "NXMCPBackgroundKeepAlive"
    static let debugLoggingKey = "NXMCPDebugLogging"
    static let didChangeNotification = Notification.Name("NXMCPServerDidChange")

    private let queue = DispatchQueue(label: "com.nyxian.mcp.server", qos: .userInitiated)
    private let logLock = NSLock()
    private var listener: NWListener?
    private var keepAliveEngine: AVAudioEngine?
    private var keepAlivePlayer: AVAudioPlayerNode?
    private var observersInstalled = false
    private(set) var isRunning: Bool = false
    var isHeadlessDaemon: Bool = false
    private(set) var isRemoteDaemonActive: Bool = false
    private(set) var lastError: String?
    private(set) var lastBuildSummary: [String: Any] = [:]

    var isDebugLoggingEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.debugLoggingKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.debugLoggingKey)
            if newValue {
                debugLog("Debug logging enabled")
            }
            notifyChange()
        }
    }

    var debugLogURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("mcp-debug.log")
    }

    func debugLog(_ message: String) {
        guard isDebugLoggingEnabled else { return }
        let df = ISO8601DateFormatter()
        let line = "[\(df.string(from: Date()))] \(message)\n"
        logLock.lock()
        defer { logLock.unlock() }
        let url = debugLogURL
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile()
            if let data = line.data(using: .utf8) { fh.write(data) }
            try? fh.close()
        } else {
            try? line.data(using: .utf8)?.write(to: url, options: .atomic)
        }
    }

    func readDebugLog(maxBytes: Int = 65536) -> String {
        logLock.lock()
        defer { logLock.unlock() }
        guard let data = try? Data(contentsOf: debugLogURL) else {
            return "No debug logs recorded yet."
        }
        let slice = data.suffix(maxBytes)
        return String(decoding: slice, as: UTF8.self)
    }

    func clearDebugLogs() {
        logLock.lock()
        defer { logLock.unlock() }
        try? FileManager.default.removeItem(at: debugLogURL)
    }

    func registeredTools() -> [[String: Any]] {
        return toolDefinitions()
    }

    func aiFirstRunPrompt() -> String {
        let ip = Self.localIPAddress() ?? "127.0.0.1"
        let endpoint = "http://\(ip):\(port)/mcp"
        let tools = toolDefinitions()
        let toolLines = tools.compactMap { t -> String? in
            guard let name = t["name"] as? String, let desc = t["description"] as? String else { return nil }
            return "- `\(name)`: \(desc)"
        }.joined(separator: "\n")

        return """
        You are connected to **NyxianMCP** running on my iPhone (iOS \(UIDevice.current.systemVersion)).

        ### Connection Details
        - **Endpoint:** `\(endpoint)`
        - **Health check:** `GET http://\(ip):\(port)/health`
        - **Auth header:** `Authorization: Bearer \(token)`
        - **USB alternative:** Run `iproxy \(port) \(port)` on PC and connect to `http://127.0.0.1:\(port)/mcp`.
        - **PC Bridge:** `Tools/nyxian-mcp/nyxian_mcp.py` (set `NYXIAN_MCP_URL` and `NYXIAN_MCP_TOKEN`).

        ### Recommended Workflow
        1. Call `doctor` to verify SDK, TrollStore, free space, and shell health.
        2. Call `list_projects` (or `create_project`) and use `list_files`, `read_file`, `write_file`, `patch_file`, or `pc_push_project` to edit code.
        3. Call `build_project` (`type: "run"`) to compile, sign, install, and launch on device (use `clean_cache` if a build gets stuck).
        4. Call `get_diagnostics`, `get_build_log`, `screenshot`, `get_crash_logs` / `read_crash_log`, `restart_app`, and `reset_app_data` to verify and test cleanly.

        ### Available Tools (\(tools.count))
        \(toolLines)
        """
    }

    private override init() {
        super.init()
        _ = self.token
    }

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            if !isHeadlessDaemon { syncSharedConfig() }
            if newValue {
                start()
            } else {
                stop()
            }
        }
    }

    var port: UInt16 {
        get {
            let saved = UserDefaults.standard.integer(forKey: Self.portKey)
            if saved >= 1024 && saved <= 65535 {
                return UInt16(saved)
            }
            return 8377
        }
        set {
            let clamped = max(1024, min(65535, Int(newValue)))
            UserDefaults.standard.set(clamped, forKey: Self.portKey)
            if !isHeadlessDaemon { syncSharedConfig() }
            if isRunning {
                stop()
                start()
            } else {
                notifyChange()
            }
        }
    }

    var keepAwake: Bool {
        get { UserDefaults.standard.bool(forKey: Self.keepAwakeKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.keepAwakeKey)
            applyKeepAwake()
            notifyChange()
        }
    }

    var backgroundKeepAlive: Bool {
        get { UserDefaults.standard.bool(forKey: Self.backgroundKeepAliveKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.backgroundKeepAliveKey)
            updateBackgroundKeepAlive()
            notifyChange()
        }
    }

    var token: String {
        if let existing = UserDefaults.standard.string(forKey: Self.tokenKey), !existing.isEmpty {
            return existing
        }
        return regenerateToken()
    }

    @discardableResult
    func regenerateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let generated = bytes.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(generated, forKey: Self.tokenKey)
        notifyChange()
        return generated
    }

    private func sharedConfigURL() -> URL {
        return NXBootstrap.shared().rootURL.appendingPathComponent("mcp_config.json")
    }

    func syncSharedConfig() {
        let dict: [String: Any] = [
            "enabled": isEnabled,
            "port": Int(port),
            "token": token,
            "keep_awake": keepAwake,
            "background_keep_alive": backgroundKeepAlive,
            "debug_logging": isDebugLoggingEnabled
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: sharedConfigURL(), options: .atomic)
        }
    }

    func reloadFromSharedConfig() {
        guard let data = try? Data(contentsOf: sharedConfigURL()),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        if let tok = dict["token"] as? String, !tok.isEmpty {
            UserDefaults.standard.set(tok, forKey: Self.tokenKey)
        }
        if let p = dict["port"] as? Int, p >= 1024, p <= 65535 {
            UserDefaults.standard.set(p, forKey: Self.portKey)
        }
        if let dbg = dict["debug_logging"] as? Bool {
            UserDefaults.standard.set(dbg, forKey: Self.debugLoggingKey)
        }
        if let enabled = dict["enabled"] as? Bool {
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        }
    }

    func isDaemonReachableLocally() -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
        var req = URLRequest(url: url, timeoutInterval: 0.6)
        req.httpMethod = "GET"
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let data = data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               (obj["ok"] as? Bool) == true {
                ok = true
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 0.8)
        return ok
    }

    @objc static func startHeadless() {
        NXBuilder.isHeadless = true
        shared.isHeadlessDaemon = true
        shared.reloadFromSharedConfig()
        shared.start()
    }

    func startIfEnabled() {
        if !isHeadlessDaemon {
            syncSharedConfig()
            if isDaemonReachableLocally() {
                isRemoteDaemonActive = true
                isRunning = false
                notifyChange()
                return
            }
            isRemoteDaemonActive = false
        }
        if isEnabled && !isRunning {
            start()
        }
        applyKeepAwake()
    }

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.lastError = nil

            guard let nwPort = NWEndpoint.Port(rawValue: self.port) else {
                self.lastError = "Invalid port \(self.port)"
                self.isRunning = false
                self.notifyChange()
                return
            }

            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                let newListener = try NWListener(using: params, on: nwPort)
                newListener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                        self.applyKeepAwake()
                        self.notifyChange()
                    case .failed(let err):
                        self.isRunning = false
                        self.lastError = err.localizedDescription
                        self.applyKeepAwake()
                        self.notifyChange()
                    case .cancelled:
                        self.isRunning = false
                        self.applyKeepAwake()
                        self.notifyChange()
                    default:
                        break
                    }
                }
                newListener.newConnectionHandler = { [weak self] conn in
                    self?.handleConnection(conn)
                }
                self.listener = newListener
                newListener.start(queue: self.queue)
            } catch {
                self.isRunning = false
                self.lastError = error.localizedDescription
                self.notifyChange()
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.isRunning = false
            self.applyKeepAwake()
            self.notifyChange()
        }
    }

    private func applyKeepAwake() {
        if !isHeadlessDaemon {
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = (self.isEnabled && self.keepAwake)
            }
            installLifecycleObservers()
            updateBackgroundKeepAlive()
        }
    }

    private func installLifecycleObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue),
              type == .ended else { return }
        updateBackgroundKeepAlive()
    }

    @objc private func handleWillEnterForeground() {
        if isEnabled && !isRunning {
            start()
        }
        updateBackgroundKeepAlive()
    }

    private func updateBackgroundKeepAlive() {
        let shouldRun = isEnabled && isRunning && backgroundKeepAlive
        DispatchQueue.main.async {
            if shouldRun {
                self.startSilentAudioIfNeeded()
            } else {
                self.stopSilentAudio()
            }
        }
    }

    private func startSilentAudioIfNeeded() {
        if let engine = keepAliveEngine, engine.isRunning { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return }
            buffer.frameLength = 44100
            if let channelData = buffer.floatChannelData?[0] {
                memset(channelData, 0, Int(buffer.frameLength) * MemoryLayout<Float>.size)
            }

            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.0
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            player.play()

            self.keepAliveEngine = engine
            self.keepAlivePlayer = player
            debugLog("Background keep-alive audio session started")
        } catch {
            debugLog("Background keep-alive start failed: \(error.localizedDescription)")
        }
    }

    private func stopSilentAudio() {
        keepAlivePlayer?.stop()
        keepAliveEngine?.stop()
        keepAlivePlayer = nil
        keepAliveEngine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func notifyChange() {
        if !isHeadlessDaemon {
            syncSharedConfig()
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    static func localIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "utun0" || name == "utun1" || name == "utun2" || name == "pdp_ip0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                   &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostname)
                        if name == "en0" {
                            return ip
                        }
                        if address == nil {
                            address = ip
                        }
                    }
                }
            }
        }
        return address
    }

    // MARK: - HTTP Connection Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var acc = buffer
            if let data { acc.append(data) }

            if let parsed = self.parseHTTPRequest(acc) {
                self.dispatchHTTPRequest(parsed, on: connection)
                return
            }

            if isComplete || error != nil {
                connection.cancel()
                return
            }

            if acc.count > 16 * 1024 * 1024 {
                self.sendHTTPResponse(on: connection, status: "413 Payload Too Large", body: Data("{\"error\":\"Payload too large\"}".utf8))
                return
            }
            self.receiveHTTPRequest(on: connection, buffer: acc)
        }
    }

    private struct HTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private func parseHTTPRequest(_ data: Data) -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return nil }
        let headerData = data[..<range.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let idx = line.firstIndex(of: ":") {
                let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        let bodyStart = range.upperBound
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        if data.count - bodyStart < contentLength {
            return nil
        }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        return HTTPRequest(method: method, path: path, headers: headers, body: body)
    }

    private func dispatchHTTPRequest(_ req: HTTPRequest, on connection: NWConnection) {
        if req.method == "GET" && (req.path == "/health" || req.path == "/") {
            let health: [String: Any] = [
                "status": "ok",
                "app": "Nyxian",
                "trollstore": NXTrollStoreSupport.isTrollStoreAvailable(),
                "trollstore_mode": NXTrollStoreSupport.useTrollStoreMode(),
                "building": NXBuilder.builds,
                "port": Int(port)
            ]
            let body = (try? JSONSerialization.data(withJSONObject: health)) ?? Data("{\"status\":\"ok\"}".utf8)
            sendHTTPResponse(on: connection, status: "200 OK", body: body)
            return
        }

        let auth = req.headers["authorization"] ?? ""
        let expected = "Bearer \(token)"
        guard auth == expected else {
            debugLog("401 Unauthorized \(req.method) \(req.path)")
            sendHTTPResponse(on: connection, status: "401 Unauthorized", body: Data("{\"error\":\"Unauthorized\"}".utf8))
            return
        }

        guard req.method == "POST" && req.path.hasPrefix("/mcp") else {
            sendHTTPResponse(on: connection, status: "404 Not Found", body: Data("{\"error\":\"Not found\"}".utf8))
            return
        }

        guard let json = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any] else {
            sendJSONRPCError(on: connection, id: NSNull(), code: -32700, message: "Parse error")
            return
        }

        let id = json["id"]
        guard let method = json["method"] as? String else {
            sendJSONRPCError(on: connection, id: id ?? NSNull(), code: -32600, message: "Invalid Request")
            return
        }

        let params = json["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let result: [String: Any] = [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "NyxianMCP", "version": "1.0.0"]
            ]
            sendJSONRPCResult(on: connection, id: id ?? NSNull(), result: result)

        case "notifications/initialized":
            sendHTTPResponse(on: connection, status: "204 No Content", body: Data())

        case "ping":
            sendJSONRPCResult(on: connection, id: id ?? NSNull(), result: [:])

        case "tools/list":
            sendJSONRPCResult(on: connection, id: id ?? NSNull(), result: ["tools": toolDefinitions()])

        case "tools/call":
            guard let name = params["name"] as? String else {
                sendJSONRPCError(on: connection, id: id ?? NSNull(), code: -32602, message: "Missing tool name")
                return
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            DispatchQueue.global(qos: .userInitiated).async {
                let start = CFAbsoluteTimeGetCurrent()
                let response = self.executeTool(name: name, args: args)
                let ms = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
                let isErr = (response["isError"] as? Bool) ?? false
                self.debugLog("tool=\(name) duration=\(ms)ms error=\(isErr)")
                self.sendJSONRPCResult(on: connection, id: id ?? NSNull(), result: response)
            }

        default:
            sendJSONRPCError(on: connection, id: id ?? NSNull(), code: -32601, message: "Method not found: \(method)")
        }
    }

    private func sendJSONRPCResult(on connection: NWConnection, id: Any, result: Any) {
        let payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        sendHTTPResponse(on: connection, status: "200 OK", body: data)
    }

    private func sendJSONRPCError(on connection: NWConnection, id: Any, code: Int, message: String) {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message]
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        sendHTTPResponse(on: connection, status: "200 OK", body: data)
    }

    private func sendHTTPResponse(on connection: NWConnection, status: String, body: Data) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var full = Data(header.utf8)
        full.append(body)
        connection.send(content: full, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Tool Definitions

    private func toolDefinitions() -> [[String: Any]] {
        func tool(_ name: String, _ desc: String, _ props: [String: Any], _ required: [String] = []) -> [String: Any] {
            var schema: [String: Any] = ["type": "object", "properties": props]
            if !required.isEmpty { schema["required"] = required }
            return ["name": name, "description": desc, "inputSchema": schema]
        }
        return [
            tool("list_projects", "List all Nyxian projects with name, bundleId, scheme, and path.", [:]),
            tool("create_project", "Create a new Nyxian project.", [
                "name": ["type": "string"],
                "organization": ["type": "string", "description": "Optional org prefix, default com.example"],
                "scheme": ["type": "string", "description": "app, utility, or kext (default app)"],
                "language": ["type": "string", "description": "swift, objc, cxx, or c (default swift)"],
                "interface": ["type": "string", "description": "swiftui or uikit (default swiftui)"]
            ], ["name"]),
            tool("rename_project", "Rename an existing project's display name.", [
                "project": ["type": "string", "description": "Project name, UUID folder, or bundleId"],
                "new_name": ["type": "string"]
            ], ["project", "new_name"]),
            tool("delete_project", "Delete a Nyxian project.", [
                "project": ["type": "string"]
            ], ["project"]),
            tool("get_project_config", "Read Config/Project.plist of a project.", [
                "project": ["type": "string"]
            ], ["project"]),
            tool("update_project_config", "Update keys in Config/Project.plist.", [
                "project": ["type": "string"],
                "updates": ["type": "object", "description": "Key-value pairs to set in Project.plist"]
            ], ["project", "updates"]),
            tool("list_files", "List files inside a Nyxian project.", [
                "project": ["type": "string"],
                "subpath": ["type": "string", "description": "Optional relative subdirectory"]
            ], ["project"]),
            tool("read_file", "Read a UTF-8 file inside a Nyxian project.", [
                "project": ["type": "string"],
                "path": ["type": "string"]
            ], ["project", "path"]),
            tool("write_file", "Create or overwrite a UTF-8 file inside a Nyxian project.", [
                "project": ["type": "string"],
                "path": ["type": "string"],
                "content": ["type": "string"],
                "allow_config": ["type": "boolean", "description": "Required to write inside Config/"]
            ], ["project", "path", "content"]),
            tool("patch_file", "Find and replace an exact string in a project file.", [
                "project": ["type": "string"],
                "path": ["type": "string"],
                "target": ["type": "string"],
                "replacement": ["type": "string"],
                "allow_config": ["type": "boolean"]
            ], ["project", "path", "target", "replacement"]),
            tool("delete_file", "Delete a file or folder inside a Nyxian project.", [
                "project": ["type": "string"],
                "path": ["type": "string"],
                "allow_config": ["type": "boolean"]
            ], ["project", "path"]),
            tool("search_in_project", "Search text across all source files in a project.", [
                "project": ["type": "string"],
                "query": ["type": "string"]
            ], ["project", "query"]),
            tool("build_project", "Compile, sign, and run or export a Nyxian project.", [
                "project": ["type": "string"],
                "type": ["type": "string", "description": "run (default) or export"]
            ], ["project"]),
            tool("get_build_status", "Check whether a build is running and the last build result.", [:]),
            tool("get_diagnostics", "Read compiler and linker diagnostics from Issue Navigator (debug.json).", [
                "project": ["type": "string"]
            ], ["project"]),
            tool("get_build_log", "Return the last build output, diagnostics, or compiler trace log.", [
                "project": ["type": "string", "description": "Optional project to include diagnostics for"]
            ]),
            tool("install_ipa", "Install an .ipa at a path using TrollStore.", [
                "path": ["type": "string"]
            ], ["path"]),
            tool("uninstall_app", "Uninstall an app by bundle identifier via TrollStore.", [
                "bundle_id": ["type": "string"]
            ], ["bundle_id"]),
            tool("launch_app", "Launch an installed app by bundle identifier.", [
                "bundle_id": ["type": "string"]
            ], ["bundle_id"]),
            tool("kill_app", "Terminate a running process by name or bundle identifier.", [
                "name": ["type": "string"]
            ], ["name"]),
            tool("list_apps", "List installed user/TrollStore applications.", [:]),
            tool("list_dir", "List files and folders in any directory path on the device.", [
                "path": ["type": "string"]
            ], ["path"]),
            tool("read_system_file", "Read a file from any path on the device (UTF-8 or base64).", [
                "path": ["type": "string"],
                "max_bytes": ["type": "integer"],
                "encoding": ["type": "string", "description": "utf8 (default) or base64"]
            ], ["path"]),
            tool("screenshot", "Capture a PNG screenshot of Nyxian's active window (including LiveContainer guest apps).", [:]),
            tool("get_crash_logs", "List recent .ips/.crash crash logs on the device with optional app/process filter.", [
                "filter": ["type": "string", "description": "Optional case-insensitive substring filter (e.g. app or process name)"],
                "limit": ["type": "integer", "description": "Max logs to return (default 20)"]
            ]),
            tool("read_crash_log", "Read and summarize a crash log (.ips/.crash) by filename or path (extracts exception, termination, and crashing thread).", [
                "name": ["type": "string"],
                "raw": ["type": "boolean", "description": "Set true to return raw file text instead of parsed summary"],
                "max_bytes": ["type": "integer"]
            ], ["name"]),
            tool("get_device_info", "Get iOS version, device model, TrollStore status, and local IP.", [:]),
            tool("get_clipboard", "Read current iOS pasteboard text.", [:]),
            tool("set_clipboard", "Write text to the iOS pasteboard.", [
                "text": ["type": "string"]
            ], ["text"]),
            tool("open_url", "Open a URL or app URL scheme on the device.", [
                "url": ["type": "string"]
            ], ["url"]),
            tool("run_command", "Execute a shell command on device (requires TrollStore/jailbreak shell).", [
                "command": ["type": "string"]
            ], ["command"]),
            tool("clean_cache", "Clear a project's build cache and/or Nyxian's Swift module cache.", [
                "project": ["type": "string", "description": "Optional project name/UUID/bundleId (required when scope is project or all)"],
                "scope": ["type": "string", "description": "project (default), swift, or all"]
            ]),
            tool("restart_app", "Kill and relaunch an installed app fresh on the iPhone.", [
                "bundle_id": ["type": "string"]
            ], ["bundle_id"]),
            tool("reset_app_data", "Wipe an installed app's Documents, Caches, and Preferences for clean-state testing.", [
                "bundle_id": ["type": "string"]
            ], ["bundle_id"]),
            tool("doctor", "Run a full health check of iPhone storage, SDK, jailbreak/TrollStore capabilities, shell, and MCP status.", [:]),
            tool("respring", "Restart SpringBoard (sbreload / killall SpringBoard). Requires jailbreak.", [:]),
            tool("refresh_icon_cache", "Refresh Home Screen icon cache (trollstorehelper refresh / uicache).", [:])
        ]
    }

    // MARK: - Tool Execution

    private func textResult(_ text: String, isError: Bool = false) -> [String: Any] {
        return [
            "content": [["type": "text", "text": text]],
            "isError": isError
        ]
    }

    private func jsonResult(_ obj: Any, isError: Bool = false) -> [String: Any] {
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return textResult(str, isError: isError)
        }
        return textResult(String(describing: obj), isError: isError)
    }

    private func projectsRootURL() -> URL {
        return NXBootstrap.shared().rootURL.appendingPathComponent("Projects")
    }

    private func allProjects() -> [NXProject] {
        guard let raw = NXProject.listProjects(at: projectsRootURL()) as? [String: [NXProject]] else {
            return []
        }
        return raw.values.flatMap { $0 }
    }

    private func resolveProject(_ identifier: String) -> NXProject? {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let projects = allProjects()
        return projects.first { $0.url.lastPathComponent == trimmed }
            ?? projects.first { ($0.projectConfig.bundleid ?? "").caseInsensitiveCompare(trimmed) == .orderedSame }
            ?? projects.first { ($0.projectConfig.displayName ?? "").caseInsensitiveCompare(trimmed) == .orderedSame }
            ?? projects.first { ($0.projectConfig.executable ?? "").caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    private func resolveSafePath(in project: NXProject, relativePath: String, allowConfig: Bool) -> URL? {
        let root = project.url.standardizedFileURL.resolvingSymlinksInPath()
        let cleaned = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleaned.isEmpty { return root }
        let candidate = root.appendingPathComponent(cleaned).standardizedFileURL.resolvingSymlinksInPath()
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path == root.path || candidate.path.hasPrefix(rootPath) else {
            return nil
        }
        if !allowConfig {
            let rel = String(candidate.path.dropFirst(rootPath.count))
            if rel == "Config" || rel.hasPrefix("Config/") {
                return nil
            }
        }
        return candidate
    }

    private func executeTool(name: String, args: [String: Any]) -> [String: Any] {
        switch name {
        case "list_projects":
            let list = allProjects().map { p -> [String: Any] in
                [
                    "id": p.url.lastPathComponent,
                    "name": p.projectConfig.displayName ?? p.projectConfig.executable ?? "Unknown",
                    "executable": p.projectConfig.executable ?? "Unknown",
                    "bundle_id": p.projectConfig.bundleid ?? "",
                    "deployment_target": p.projectConfig.deploymentTarget ?? "",
                    "path": p.url.path
                ]
            }
            return jsonResult(["projects": list])

        case "create_project":
            guard let name = args["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return textResult("Missing project name", isError: true)
            }
            let org = (args["organization"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "com.example"
            let cleanName = name.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
            let bundleId = "\(org).\(cleanName.isEmpty ? "App" : cleanName)"
            let schemeStr = (args["scheme"] as? String ?? "app").lowercased()
            let scheme: NXProjectSchemeKind = (schemeStr == "utility") ? .utility : (schemeStr == "kext" ? .kSurfaceKext : .app)
            let langStr = (args["language"] as? String ?? "swift").lowercased()
            let lang: NXProjectLanguageKind = (langStr == "objc") ? .objectiveC : (langStr == "cxx" || langStr == "cpp" ? .CXX : (langStr == "c" ? .C : .swift))
            let ifaceStr = (args["interface"] as? String ?? "swiftui").lowercased()
            let iface: NXProjectInterfaceKind = (ifaceStr == "uikit") ? .uiKit : .swiftUI

            guard let project = NXProject.createProject(
                at: projectsRootURL(),
                withName: name,
                withOrganizationIdentifier: org,
                withBundleIdentifier: bundleId,
                withSchemeKind: scheme,
                withLanguageKind: lang,
                withInterfaceKind: iface
            ) else {
                return textResult("Failed to create project", isError: true)
            }
            return jsonResult([
                "id": project.url.lastPathComponent,
                "name": project.projectConfig.displayName ?? name,
                "bundle_id": project.projectConfig.bundleid ?? bundleId,
                "path": project.url.path
            ])

        case "rename_project":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let newName = (args["new_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !newName.isEmpty else {
                return textResult("Project not found or invalid new_name", isError: true)
            }
            let plistURL = project.url.appendingPathComponent("Config/Project.plist")
            guard let data = try? Data(contentsOf: plistURL),
                  var plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                return textResult("Could not read Project.plist", isError: true)
            }
            plist["NXDisplayName"] = newName
            if var info = plist["NXBundleInfo"] as? [String: Any] {
                info["CFBundleDisplayName"] = newName
                info["CFBundleName"] = newName
                plist["NXBundleInfo"] = info
            }
            guard let outData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else {
                return textResult("Failed to serialize Project.plist", isError: true)
            }
            do {
                try outData.write(to: plistURL, options: .atomic)
                project.projectConfig.reloadData()
                return jsonResult(["ok": true, "name": newName])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "delete_project":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey) else {
                return textResult("Project not found", isError: true)
            }
            do {
                try FileManager.default.removeItem(at: project.url)
                return jsonResult(["ok": true, "deleted": project.url.lastPathComponent])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "get_project_config":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey) else {
                return textResult("Project not found", isError: true)
            }
            let plistURL = project.url.appendingPathComponent("Config/Project.plist")
            guard let data = try? Data(contentsOf: plistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                return textResult("Could not read Project.plist", isError: true)
            }
            return jsonResult(plist)

        case "update_project_config":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let updates = args["updates"] as? [String: Any] else {
                return textResult("Project not found or invalid updates", isError: true)
            }
            let plistURL = project.url.appendingPathComponent("Config/Project.plist")
            guard let data = try? Data(contentsOf: plistURL),
                  var plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                return textResult("Could not read Project.plist", isError: true)
            }
            for (k, v) in updates { plist[k] = v }
            guard let outData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else {
                return textResult("Failed to serialize Project.plist", isError: true)
            }
            do {
                try outData.write(to: plistURL, options: .atomic)
                project.projectConfig.reloadData()
                return jsonResult(["ok": true])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "list_files":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey) else {
                return textResult("Project not found", isError: true)
            }
            let subpath = args["subpath"] as? String ?? ""
            guard let targetDir = resolveSafePath(in: project, relativePath: subpath, allowConfig: true) else {
                return textResult("Invalid path", isError: true)
            }
            let base = project.url.standardizedFileURL.resolvingSymlinksInPath().path
            let prefix = base.hasSuffix("/") ? base : base + "/"
            var files: [[String: Any]] = []
            if let enumerator = FileManager.default.enumerator(at: targetDir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
                    let rel = resolved.hasPrefix(prefix) ? String(resolved.dropFirst(prefix.count)) : url.lastPathComponent
                    if rel.hasPrefix(".cache") || rel.hasPrefix("Cache") { continue }
                    let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    files.append([
                        "path": rel,
                        "is_dir": vals?.isDirectory ?? false,
                        "size": vals?.fileSize ?? 0
                    ])
                }
            }
            return jsonResult(["files": files])

        case "read_file":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let path = args["path"] as? String,
                  let url = resolveSafePath(in: project, relativePath: path, allowConfig: true) else {
                return textResult("Project or file path invalid", isError: true)
            }
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                return textResult(text)
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "write_file":
            let allowConfig = args["allow_config"] as? Bool ?? false
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let path = args["path"] as? String,
                  let content = args["content"] as? String,
                  let url = resolveSafePath(in: project, relativePath: path, allowConfig: allowConfig) else {
                return textResult("Project or file path invalid (pass allow_config=true for Config/)", isError: true)
            }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: url, atomically: true, encoding: .utf8)
                return jsonResult(["ok": true, "path": path, "bytes": content.utf8.count])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "patch_file":
            let allowConfig = args["allow_config"] as? Bool ?? false
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let path = args["path"] as? String,
                  let target = args["target"] as? String,
                  let replacement = args["replacement"] as? String,
                  let url = resolveSafePath(in: project, relativePath: path, allowConfig: allowConfig) else {
                return textResult("Invalid arguments or path", isError: true)
            }
            do {
                let original = try String(contentsOf: url, encoding: .utf8)
                guard original.contains(target) else {
                    return textResult("Target string not found in \(path)", isError: true)
                }
                let updated = original.replacingOccurrences(of: target, with: replacement)
                try updated.write(to: url, atomically: true, encoding: .utf8)
                return jsonResult(["ok": true, "path": path])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "delete_file":
            let allowConfig = args["allow_config"] as? Bool ?? false
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let path = args["path"] as? String,
                  let url = resolveSafePath(in: project, relativePath: path, allowConfig: allowConfig),
                  url.path != project.url.standardizedFileURL.resolvingSymlinksInPath().path else {
                return textResult("Invalid path", isError: true)
            }
            do {
                try FileManager.default.removeItem(at: url)
                return jsonResult(["ok": true, "deleted": path])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "search_in_project":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey),
                  let query = args["query"] as? String, !query.isEmpty else {
                return textResult("Project not found or empty query", isError: true)
            }
            let base = project.url.standardizedFileURL.resolvingSymlinksInPath().path
            let prefix = base.hasSuffix("/") ? base : base + "/"
            var matches: [[String: Any]] = []
            if let enumerator = FileManager.default.enumerator(at: project.url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
                    let rel = resolved.hasPrefix(prefix) ? String(resolved.dropFirst(prefix.count)) : url.lastPathComponent
                    for (idx, line) in text.components(separatedBy: .newlines).enumerated() {
                        if line.localizedCaseInsensitiveContains(query) {
                            matches.append(["path": rel, "line": idx + 1, "text": line.trimmingCharacters(in: .whitespaces)])
                            if matches.count >= 200 { break }
                        }
                    }
                    if matches.count >= 200 { break }
                }
            }
            return jsonResult(["matches": matches])

        case "build_project":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey) else {
                return textResult("Project not found", isError: true)
            }
            if NXBuilder.builds {
                return textResult("Another build is already in progress", isError: true)
            }
            let typeStr = (args["type"] as? String ?? "run").lowercased()
            let buildType: NXBuilder.BuildType = (typeStr == "export") ? .export : .run

            let sem = DispatchSemaphore(value: 0)
            var buildOK = false
            var buildOutput: String?

            DispatchQueue.main.async {
                NXBuilder.builds = true
                NXDocumentManager.shared().saveAll {
                    NXBuilder.buildProject(withProject: project, buildType: buildType) { success, output in
                        NXBuilder.builds = false
                        buildOK = success
                        buildOutput = output
                        sem.signal()
                    }
                }
            }

            _ = sem.wait(timeout: .now() + 300)
            let diags = readDiagnosticsArray(for: project)
            let summary: [String: Any] = [
                "success": buildOK,
                "type": typeStr,
                "output": buildOutput ?? "",
                "bundle_id": project.projectConfig.bundleid ?? "",
                "diagnostics": diags
            ]
            lastBuildSummary = summary
            return jsonResult(summary, isError: !buildOK)

        case "get_build_status":
            var statusPayload: [String: Any] = [
                "building": NXBuilder.builds,
                "last_build": lastBuildSummary
            ]
            if let projKey = args["project"] as? String,
               let project = resolveProject(projKey),
               let reportData = try? Data(contentsOf: project.cacheURL.appendingPathComponent("build_report.json")),
               let reportObj = try? JSONSerialization.jsonObject(with: reportData) {
                statusPayload["build_report"] = reportObj
            }
            return jsonResult(statusPayload)

        case "get_diagnostics":
            guard let projKey = args["project"] as? String, let project = resolveProject(projKey) else {
                return textResult("Project not found", isError: true)
            }
            return jsonResult(["diagnostics": readDiagnosticsArray(for: project)])

        case "get_build_log":
            var payload: [String: Any] = ["building": NXBuilder.builds, "last_build": lastBuildSummary]
            if let projKey = args["project"] as? String, let project = resolveProject(projKey) {
                payload["diagnostics"] = readDiagnosticsArray(for: project)
                let argsPath = project.cacheURL.appendingPathComponent("args.txt")
                if let argsText = try? String(contentsOf: argsPath, encoding: .utf8) {
                    payload["args"] = String(argsText.prefix(8192))
                }
                let reportPath = project.cacheURL.appendingPathComponent("build_report.json")
                if let reportData = try? Data(contentsOf: reportPath),
                   let reportObj = try? JSONSerialization.jsonObject(with: reportData) {
                    payload["build_report"] = reportObj
                }
            }
            return jsonResult(payload)

        case "install_ipa":
            guard let path = args["path"] as? String else {
                return textResult("Missing path", isError: true)
            }
            do {
                try NXTrollStoreSupport.installIpa(atPath: path)
                return jsonResult(["ok": true, "path": path])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "uninstall_app":
            guard let bundleID = args["bundle_id"] as? String, !bundleID.isEmpty else {
                return textResult("Missing bundle_id", isError: true)
            }
            do {
                try NXTrollStoreSupport.uninstallApplication(withBundleIdentifier: bundleID)
                return jsonResult(["ok": true, "bundle_id": bundleID])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "launch_app":
            guard let bundleID = args["bundle_id"] as? String else {
                return textResult("Missing bundle_id", isError: true)
            }
            do {
                try NXTrollStoreSupport.openApplication(withBundleIdentifier: bundleID)
                return jsonResult(["ok": true, "bundle_id": bundleID])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "kill_app":
            guard let target = args["name"] as? String, !target.isEmpty else {
                return textResult("Missing process name", isError: true)
            }
            let safe = target.replacingOccurrences(of: "'", with: "'\\''")
            return runShellCommand("killall -9 '\(safe)' 2>&1 || pkill -9 -f '\(safe)' 2>&1")

        case "list_apps":
            guard let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
                  let ws = wsClass.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject,
                  let apps = ws.perform(NSSelectorFromString("allInstalledApplications"))?.takeUnretainedValue() as? [NSObject] else {
                return textResult("LSApplicationWorkspace unavailable", isError: true)
            }
            var list: [[String: Any]] = []
            for proxy in apps {
                let bid = proxy.value(forKey: "applicationIdentifier") as? String ?? ""
                let type = proxy.value(forKey: "applicationType") as? String ?? ""
                if type == "System" && !bid.hasPrefix("com.cr4zy") { continue }
                let name = (proxy.value(forKey: "localizedName") as? String) ?? bid
                list.append(["bundle_id": bid, "name": name, "type": type])
            }
            return jsonResult(["apps": list])

        case "list_dir":
            guard let path = args["path"] as? String, !path.isEmpty else {
                return textResult("Missing path", isError: true)
            }
            let fm = FileManager.default
            guard let entries = try? fm.contentsOfDirectory(atPath: path) else {
                return textResult("Cannot list directory: \(path)", isError: true)
            }
            var items: [[String: Any]] = []
            for entry in entries.sorted() {
                let full = (path as NSString).appendingPathComponent(entry)
                var isDir: ObjCBool = false
                fm.fileExists(atPath: full, isDirectory: &isDir)
                let attrs = try? fm.attributesOfItem(atPath: full)
                items.append([
                    "name": entry,
                    "is_dir": isDir.boolValue,
                    "size": (attrs?[.size] as? NSNumber)?.intValue ?? 0
                ])
            }
            return jsonResult(["path": path, "entries": items])

        case "read_system_file":
            guard let path = args["path"] as? String, !path.isEmpty else {
                return textResult("Missing path", isError: true)
            }
            let maxBytes = args["max_bytes"] as? Int ?? 65536
            let encoding = (args["encoding"] as? String ?? "utf8").lowercased()
            guard let data = FileManager.default.contents(atPath: path) else {
                return textResult("File not found or unreadable: \(path)", isError: true)
            }
            let slice = data.prefix(maxBytes)
            if encoding == "base64" {
                return textResult(slice.base64EncodedString())
            }
            return textResult(String(decoding: slice, as: UTF8.self))

        case "screenshot":
            if isHeadlessDaemon {
                return textResult("Nyxian is running in headless daemon mode (UI closed). Open Nyxian or use PC USB device_screenshot to capture the device screen.", isError: true)
            }
            let sem = DispatchSemaphore(value: 0)
            var pngBase64: String?
            DispatchQueue.main.async {
                if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
                   let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
                    let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
                    let image = renderer.image { _ in
                        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                    }
                    pngBase64 = image.pngData()?.base64EncodedString()
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 10)
            guard let b64 = pngBase64 else {
                return textResult("Failed to capture screenshot", isError: true)
            }
            return [
                "content": [
                    ["type": "image", "data": b64, "mimeType": "image/png"]
                ],
                "isError": false
            ]

        case "get_crash_logs":
            let limit = max(1, args["limit"] as? Int ?? 20)
            let filter = (args["filter"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let dir = "/var/mobile/Library/Logs/CrashReporter"
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(atPath: dir) else {
                return textResult("Cannot access CrashReporter directory", isError: true)
            }
            let matching = files.filter { name in
                guard name.hasSuffix(".ips") || name.hasSuffix(".crash") else { return false }
                if !filter.isEmpty && !name.localizedCaseInsensitiveContains(filter) { return false }
                return true
            }
            let df = ISO8601DateFormatter()
            let sorted = matching.sorted { a, b in
                let da = (try? fm.attributesOfItem(atPath: "\(dir)/\(a)")[.modificationDate] as? Date) ?? .distantPast
                let db = (try? fm.attributesOfItem(atPath: "\(dir)/\(b)")[.modificationDate] as? Date) ?? .distantPast
                return da > db
            }
            let detailed = sorted.prefix(limit).map { name -> [String: Any] in
                let full = "\(dir)/\(name)"
                let attrs = try? fm.attributesOfItem(atPath: full)
                let mod = (attrs?[.modificationDate] as? Date).map { df.string(from: $0) } ?? ""
                return [
                    "name": name,
                    "size": (attrs?[.size] as? NSNumber)?.intValue ?? 0,
                    "modified": mod
                ]
            }
            return jsonResult(["directory": dir, "filter": filter, "logs": detailed])

        case "read_crash_log":
            guard let name = args["name"] as? String else {
                return textResult("Missing name", isError: true)
            }
            let rawMode = args["raw"] as? Bool ?? false
            let maxBytes = args["max_bytes"] as? Int ?? 65536
            let path = name.hasPrefix("/") ? name : "/var/mobile/Library/Logs/CrashReporter/\(name)"
            guard let data = FileManager.default.contents(atPath: path) else {
                return textResult("Crash log not found: \(path)", isError: true)
            }
            if !rawMode, path.hasSuffix(".ips"), let summary = summarizeIPSData(data) {
                return jsonResult(summary)
            }
            let slice = data.prefix(maxBytes)
            return textResult(String(decoding: slice, as: UTF8.self))

        case "get_device_info":
            let dev = UIDevice.current
            let jb = NXJailbreakEnvironment.shared
            return jsonResult([
                "model": dev.model,
                "system_name": dev.systemName,
                "system_version": dev.systemVersion,
                "trollstore": NXTrollStoreSupport.isTrollStoreAvailable(),
                "trollstore_mode": NXTrollStoreSupport.useTrollStoreMode(),
                "jailbreak_type": jb.type.rawValue,
                "jailbreak_root": jb.rootPrefix ?? "",
                "headless_daemon": isHeadlessDaemon,
                "capabilities": jb.capabilities,
                "ip": Self.localIPAddress() ?? "unknown",
                "mcp_port": Int(port)
            ])

        case "get_clipboard":
            let sem = DispatchSemaphore(value: 0)
            var text = ""
            DispatchQueue.main.async {
                text = UIPasteboard.general.string ?? ""
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 5)
            return textResult(text)

        case "set_clipboard":
            guard let text = args["text"] as? String else {
                return textResult("Missing text", isError: true)
            }
            DispatchQueue.main.async {
                UIPasteboard.general.string = text
            }
            return jsonResult(["ok": true])

        case "open_url":
            guard let urlStr = args["url"] as? String, let url = URL(string: urlStr) else {
                return textResult("Invalid url", isError: true)
            }
            let sem = DispatchSemaphore(value: 0)
            var opened = false
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:]) { ok in
                    opened = ok
                    sem.signal()
                }
            }
            _ = sem.wait(timeout: .now() + 5)
            return jsonResult(["ok": opened, "url": urlStr], isError: !opened)

        case "run_command":
            guard let cmd = args["command"] as? String, !cmd.isEmpty else {
                return textResult("Missing command", isError: true)
            }
            return runShellCommand(cmd)

        case "clean_cache":
            let scope = (args["scope"] as? String ?? "project").lowercased()
            let fm = FileManager.default
            var cleared: [String] = []
            if scope == "project" || scope == "all" {
                if let projKey = args["project"] as? String, let project = resolveProject(projKey) {
                    try? fm.removeItem(at: project.cacheURL)
                    try? fm.createDirectory(at: project.cacheURL, withIntermediateDirectories: true)
                    cleared.append("project_cache(\(project.url.lastPathComponent))")
                } else if scope == "project" {
                    return textResult("Missing or unknown project for scope=project", isError: true)
                }
            }
            if scope == "swift" || scope == "all" {
                let bootstrap = NXBootstrap.shared()
                bootstrap.clear(bootstrap.swiftModuleCacheURL)
                bootstrap.clear(bootstrap.cacheURL)
                try? fm.removeItem(at: bootstrap.swiftModuleCacheURL)
                try? fm.createDirectory(at: bootstrap.swiftModuleCacheURL, withIntermediateDirectories: true)
                cleared.append("swift_module_cache")
            }
            return jsonResult(["ok": true, "scope": scope, "cleared": cleared])

        case "restart_app":
            guard let bundleID = args["bundle_id"] as? String, !bundleID.isEmpty else {
                return textResult("Missing bundle_id", isError: true)
            }
            terminateApp(bundleID: bundleID)
            Thread.sleep(forTimeInterval: 0.3)
            do {
                try NXTrollStoreSupport.openApplication(withBundleIdentifier: bundleID)
                return jsonResult(["ok": true, "restarted": bundleID])
            } catch {
                return textResult(error.localizedDescription, isError: true)
            }

        case "reset_app_data":
            guard let bundleID = args["bundle_id"] as? String, !bundleID.isEmpty else {
                return textResult("Missing bundle_id", isError: true)
            }
            terminateApp(bundleID: bundleID)
            guard let containerURL = dataContainerURL(forBundleID: bundleID) else {
                return textResult("Could not locate data container for \(bundleID)", isError: true)
            }
            let fm = FileManager.default
            let targets = ["Documents", "Library/Caches", "Library/Preferences"]
            var wiped: [String] = []
            for rel in targets {
                let dir = containerURL.appendingPathComponent(rel)
                if fm.fileExists(atPath: dir.path) {
                    let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
                    for item in items {
                        try? fm.removeItem(at: item)
                    }
                    wiped.append(rel)
                }
            }
            return jsonResult(["ok": true, "bundle_id": bundleID, "container": containerURL.path, "wiped": wiped])

        case "doctor":
            let fm = FileManager.default
            let bootstrap = NXBootstrap.shared()
            let bundlePath = Bundle.main.bundlePath
            let sdkExists = fm.fileExists(atPath: bootstrap.sdkURL.path)
            let homeURL = URL(fileURLWithPath: NSHomeDirectory())
            let vals = try? homeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
            let freeBytes = vals?.volumeAvailableCapacityForImportantUsage ?? 0
            let totalBytes = Int64(vals?.volumeTotalCapacity ?? 0)
            let dev = UIDevice.current
            let jb = NXJailbreakEnvironment.shared
            return jsonResult([
                "device": [
                    "model": dev.model,
                    "ios_version": dev.systemVersion,
                    "free_gb": Double(freeBytes) / 1_073_741_824.0,
                    "total_gb": Double(totalBytes) / 1_073_741_824.0
                ],
                "toolchain": [
                    "sdk_installed": sdkExists,
                    "sdk_path": bootstrap.sdkURL.path,
                    "trollstore_available": NXTrollStoreSupport.isTrollStoreAvailable(),
                    "trollstore_mode": NXTrollStoreSupport.useTrollStoreMode(),
                    "ldid_bundled": fm.isExecutableFile(atPath: "\(bundlePath)/ldid"),
                    "trollstorehelper_bundled": fm.isExecutableFile(atPath: "\(bundlePath)/trollstorehelper"),
                    "ct_bypass_bundled": fm.isExecutableFile(atPath: "\(bundlePath)/ct_bypass"),
                    "shell_path": jb.shellPath ?? "none",
                    "jailbreak_type": jb.type.rawValue,
                    "jailbreak_root": jb.rootPrefix ?? "",
                    "capabilities": jb.capabilities
                ],
                "ide": [
                    "project_count": allProjects().count,
                    "building": NXBuilder.builds,
                    "headless_daemon": isHeadlessDaemon,
                    "mcp_port": Int(port),
                    "mcp_ip": Self.localIPAddress() ?? "unknown",
                    "debug_logging": isDebugLoggingEnabled
                ]
            ])

        case "respring":
            let res = NXJailbreakEnvironment.shared.respring()
            return jsonResult(["ok": res.exitCode == 0, "exit_code": res.exitCode, "output": res.output], isError: res.exitCode != 0)

        case "refresh_icon_cache":
            if NXTrollStoreSupport.isTrollStoreAvailable() {
                do {
                    try NXTrollStoreSupport.refreshIconCache()
                    return jsonResult(["ok": true, "method": "trollstorehelper"])
                } catch {
                    if !NXJailbreakEnvironment.shared.isJailbroken {
                        return textResult(error.localizedDescription, isError: true)
                    }
                }
            }
            let res = NXJailbreakEnvironment.shared.runShell("uicache -a")
            return jsonResult(["ok": res.exitCode == 0, "exit_code": res.exitCode, "output": res.output], isError: res.exitCode != 0)

        default:
            return textResult("Unknown tool: \(name)", isError: true)
        }
    }

    private func dataContainerURL(forBundleID bundleID: String) -> URL? {
        guard let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let ws = wsClass.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject,
              let apps = ws.perform(NSSelectorFromString("allInstalledApplications"))?.takeUnretainedValue() as? [NSObject] else {
            return nil
        }
        for proxy in apps {
            let bid = proxy.value(forKey: "applicationIdentifier") as? String ?? ""
            if bid.caseInsensitiveCompare(bundleID) == .orderedSame {
                return proxy.value(forKey: "dataContainerURL") as? URL
            }
        }
        return nil
    }

    private func terminateApp(bundleID: String) {
        var names = [bundleID]
        if let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
           let ws = wsClass.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject,
           let apps = ws.perform(NSSelectorFromString("allInstalledApplications"))?.takeUnretainedValue() as? [NSObject] {
            for proxy in apps {
                let bid = proxy.value(forKey: "applicationIdentifier") as? String ?? ""
                if bid.caseInsensitiveCompare(bundleID) == .orderedSame {
                    if let exec = proxy.value(forKey: "bundleExecutable") as? String, !exec.isEmpty {
                        names.insert(exec, at: 0)
                    }
                    break
                }
            }
        }
        for n in names {
            let safe = n.replacingOccurrences(of: "'", with: "'\\''")
            _ = runShellCommand("killall -9 '\(safe)' 2>/dev/null || pkill -9 -f '\(safe)' 2>/dev/null || true")
        }
    }

    private func summarizeIPSData(_ data: Data) -> [String: Any]? {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
        guard let bodyStr = lines.count == 2 ? String(lines[1]) : text.isEmpty ? nil : text,
              let bodyData = bodyStr.data(using: .utf8),
              let payload = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] else {
            return nil
        }
        var summary: [String: Any] = [
            "procName": payload["procName"] ?? "",
            "bundleID": (payload["coalitionName"] as? String) ?? ((payload["bundleInfo"] as? [String: Any])?["CFBundleIdentifier"] as? String ?? ""),
            "osVersion": (payload["osVersion"] as? [String: Any])?["train"] ?? "",
            "captureTime": payload["captureTime"] ?? "",
            "faultingThread": payload["faultingThread"] ?? -1
        ]
        if let exc = payload["exception"] { summary["exception"] = exc }
        if let term = payload["termination"] { summary["termination"] = term }
        if let asi = payload["asi"] { summary["asi"] = asi }
        if let faultIdx = payload["faultingThread"] as? Int,
           let threads = payload["threads"] as? [[String: Any]],
           faultIdx >= 0 && faultIdx < threads.count {
            let frames = (threads[faultIdx]["frames"] as? [[String: Any]] ?? []).prefix(25)
            let images = payload["usedImages"] as? [[String: Any]] ?? []
            summary["crashingFrames"] = frames.map { f -> [String: Any] in
                var entry: [String: Any] = ["offset": f["imageOffset"] ?? 0]
                if let imgIdx = f["imageIndex"] as? Int, imgIdx >= 0 && imgIdx < images.count {
                    entry["image"] = images[imgIdx]["name"] ?? ""
                }
                if let sym = f["symbol"] { entry["symbol"] = sym }
                return entry
            }
        }
        return summary
    }

    private func runProcess(_ executable: String, args: [String]) -> [String: Any] {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return textResult("pipe() failed", isError: true) }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[0])
        posix_spawn_file_actions_addclose(&actions, fds[1])

        let allArgs = [executable] + args
        var cArgs: [UnsafeMutablePointer<CChar>?] = allArgs.map { strdup($0) }
        cArgs.append(nil)
        defer {
            cArgs.forEach { if let p = $0 { free(p) } }
            posix_spawn_file_actions_destroy(&actions)
        }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, executable, &actions, nil, &cArgs, nil)
        close(fds[1])
        guard rc == 0 else {
            close(fds[0])
            return textResult("posix_spawn failed (\(rc))", isError: true)
        }
        var output = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(fds[0], &buf, buf.count)
            if n <= 0 { break }
            output.append(buf, count: n)
        }
        close(fds[0])
        var status: Int32 = 0
        _ = waitpid(pid, &status, 0)
        let exitCode = (status >> 8) & 0xff
        return jsonResult(["exit_code": exitCode, "output": String(decoding: output, as: UTF8.self)], isError: exitCode != 0)
    }

    private func readDiagnosticsArray(for project: NXProject) -> [[String: Any]] {
        let db = DebugDatabase.getDatabase(ofPath: project.cacheURL.appendingPathComponent("debug.json").path)
        var out: [[String: Any]] = []
        for (_, obj) in db.debugObjects {
            for item in obj.debugItems {
                var entry: [String: Any] = [
                    "file": obj.title,
                    "message": item.message,
                    "severity": "\(item.severity)"
                ]
                if item.sourceLocation.isValid.boolValue {
                    entry["line"] = item.sourceLocation.line
                    entry["column"] = item.sourceLocation.column
                }
                out.append(entry)
            }
        }
        return out
    }

    private func findShellPath() -> String? {
        return NXJailbreakEnvironment.shared.shellPath
    }

    private func runShellCommand(_ command: String) -> [String: Any] {
        let res = NXJailbreakEnvironment.shared.runShell(command)
        return jsonResult(["exit_code": res.exitCode, "output": res.output], isError: res.exitCode != 0)
    }
}
