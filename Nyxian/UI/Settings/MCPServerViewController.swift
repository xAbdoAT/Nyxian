/*
 SPDX-License-Identifier: LicenseRef-EPSL-1.1

 Copyright (C) 2025 - 2026 emexlab

 This file is part of Nyxian.
*/

import UIKit

@objcMembers
class MCPServerViewController: NXUITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = "MCP Server"
        self.tableView.register(ToggleTableCell.self, forCellReuseIdentifier: ToggleTableCell.reuseIdentifier)
        NotificationCenter.default.addObserver(self, selector: #selector(serverDidChange), name: NXMCPServer.didChangeNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func serverDidChange() {
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 5
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 4 // Enable, Keep Awake, Keep Alive in Background, Debug Logging
        case 1: return 3 // Status, Endpoint URL, Port
        case 2: return 3 // Copy AI Setup Prompt, Copy Bearer Token, Regenerate Token
        case 3: return 3 // Setup Guide, Available Tools, Debug Logs
        case 4: return 2 // Environment, Headless LaunchDaemon
        default: return 0
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Server"
        case 1: return "Connection"
        case 2: return "Quick Setup & Auth"
        case 3: return "Reference & Logs"
        case 4: return "Headless Mode (Jailbreak)"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "Keep Alive in Background uses a silent audio session (.mixWithOthers) so MCP stays reachable while testing other apps without interrupting music or calls."
        }
        if section == 1, let err = NXMCPServer.shared.lastError {
            return "Last error: \(err)"
        }
        if section == 4 {
            let jb = NXJailbreakEnvironment.shared
            if jb.isJailbroken {
                return "Installs a universal LaunchDaemon (\(jb.launchDaemonsDir ?? "")) running Nyxian --mcp-headless 24/7 even when the app is closed."
            }
            return "Headless LaunchDaemon requires a RootHide, Rootless, or Rootful jailbreak. Sideloaded & TrollStore-only devices can use Keep Alive in Background above."
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let server = NXMCPServer.shared

        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Enable MCP Server", key: NXMCPServer.enabledKey, defaultValue: false)
            cell.callback = { enabled in server.isEnabled = enabled }
            return cell

        case (0, 1):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Keep Screen Awake", key: NXMCPServer.keepAwakeKey, defaultValue: false)
            cell.callback = { awake in server.keepAwake = awake }
            return cell

        case (0, 2):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Keep Alive in Background", key: NXMCPServer.backgroundKeepAliveKey, defaultValue: false)
            cell.callback = { keepAlive in server.backgroundKeepAlive = keepAlive }
            return cell

        case (0, 3):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Debug Logging", key: NXMCPServer.debugLoggingKey, defaultValue: false)
            cell.callback = { enabled in server.isDebugLoggingEnabled = enabled }
            return cell

        case (1, 0):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.textLabel?.text = "Status"
            if server.isRemoteDaemonActive {
                cell.detailTextLabel?.text = "Running (Headless Daemon)"
                cell.detailTextLabel?.textColor = .systemGreen
            } else if server.isRunning {
                cell.detailTextLabel?.text = "Running"
                cell.detailTextLabel?.textColor = .systemGreen
            } else if server.isEnabled {
                cell.detailTextLabel?.text = "Starting..."
                cell.detailTextLabel?.textColor = .systemOrange
            } else {
                cell.detailTextLabel?.text = "Stopped"
                cell.detailTextLabel?.textColor = .secondaryLabel
            }
            return cell

        case (1, 1):
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            let ip = NXMCPServer.localIPAddress() ?? "127.0.0.1"
            cell.textLabel?.text = "Endpoint URL"
            cell.detailTextLabel?.text = "http://\(ip):\(server.port)/mcp"
            cell.detailTextLabel?.textColor = .secondaryLabel
            return cell

        case (1, 2):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = "Port"
            cell.detailTextLabel?.text = "\(server.port)"
            cell.accessoryType = .disclosureIndicator
            return cell

        case (2, 0):
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "sparkles")
            cell.textLabel?.text = "Copy AI Setup Prompt"
            cell.detailTextLabel?.text = "Paste into a new AI chat to connect & explain all tools"
            cell.detailTextLabel?.textColor = .secondaryLabel
            return cell

        case (2, 1):
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            let tok = server.token
            let masked = tok.count > 12 ? "\(tok.prefix(6))...\(tok.suffix(6))" : tok
            cell.imageView?.image = UIImage(systemName: "key.fill")
            cell.textLabel?.text = "Copy Bearer Token"
            cell.detailTextLabel?.text = masked
            cell.detailTextLabel?.textColor = .secondaryLabel
            return cell

        case (2, 2):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise")
            cell.imageView?.tintColor = .systemRed
            cell.textLabel?.text = "Regenerate Token"
            cell.textLabel?.textColor = .systemRed
            return cell

        case (3, 0):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "book.fill")
            cell.textLabel?.text = "Setup & Connection Guide"
            cell.accessoryType = .disclosureIndicator
            return cell

        case (3, 1):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "wrench.and.screwdriver.fill")
            cell.textLabel?.text = "Available Tools"
            cell.detailTextLabel?.text = "\(server.registeredTools().count)"
            cell.accessoryType = .disclosureIndicator
            return cell

        case (3, 2):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "doc.text.magnifyingglass")
            cell.textLabel?.text = "Debug Logs"
            cell.accessoryType = .disclosureIndicator
            return cell

        case (4, 0):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.imageView?.image = UIImage(systemName: "cpu")
            cell.textLabel?.text = "Environment"
            cell.detailTextLabel?.text = NXJailbreakEnvironment.shared.displayName
            cell.detailTextLabel?.textColor = NXJailbreakEnvironment.shared.isJailbroken ? .systemGreen : .secondaryLabel
            return cell

        case (4, 1):
            let jb = NXJailbreakEnvironment.shared
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.imageView?.image = UIImage(systemName: "bolt.shield.fill")
            cell.textLabel?.text = "Headless LaunchDaemon"
            if !jb.isJailbroken {
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.text = "Requires Jailbreak"
                cell.detailTextLabel?.textColor = .tertiaryLabel
                cell.selectionStyle = .none
            } else if jb.isHeadlessDaemonInstalled {
                cell.detailTextLabel?.text = server.isRemoteDaemonActive ? "Active (Tap to Remove)" : "Installed (Tap to Remove)"
                cell.detailTextLabel?.textColor = .systemGreen
            } else {
                cell.detailTextLabel?.text = "Tap to Install & Start"
                cell.detailTextLabel?.textColor = view.tintColor
            }
            return cell

        default:
            return UITableViewCell()
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let server = NXMCPServer.shared

        switch (indexPath.section, indexPath.row) {
        case (1, 1):
            let ip = NXMCPServer.localIPAddress() ?? "127.0.0.1"
            UIPasteboard.general.string = "http://\(ip):\(server.port)/mcp"
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied MCP URL", withDelay: 0.0)

        case (1, 2):
            let alert = UIAlertController(title: "MCP Server Port", message: "Choose a port between 1024 and 65535.", preferredStyle: .alert)
            alert.addTextField { tf in
                tf.text = "\(server.port)"
                tf.keyboardType = .numberPad
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in
                if let text = alert.textFields?.first?.text,
                   let val = UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)),
                   val >= 1024 {
                    server.port = val
                }
            })
            present(alert, animated: true)

        case (2, 0):
            UIPasteboard.general.string = server.aiFirstRunPrompt()
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied AI Setup Prompt", withDelay: 0.0)

        case (2, 1):
            UIPasteboard.general.string = server.token
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied Bearer token", withDelay: 0.0)

        case (2, 2):
            let alert = UIAlertController(title: "Regenerate Token?", message: "Existing PC MCP clients will need the new token.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Regenerate", style: .destructive) { _ in
                server.regenerateToken()
                NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Token regenerated", withDelay: 0.0)
            })
            present(alert, animated: true)

        case (3, 0):
            navigationController?.pushViewController(MCPGuideListViewController(style: .insetGrouped), animated: true)

        case (3, 1):
            navigationController?.pushViewController(MCPToolsViewController(style: .insetGrouped), animated: true)

        case (3, 2):
            navigationController?.pushViewController(MCPDebugLogViewController(), animated: true)

        case (4, 1):
            let jb = NXJailbreakEnvironment.shared
            guard jb.isJailbroken else { break }
            if jb.isHeadlessDaemonInstalled {
                let alert = UIAlertController(title: "Remove Headless Daemon?", message: "This stops and removes \(NXJailbreakEnvironment.daemonLabel) from \(jb.launchDaemonsDir ?? "LaunchDaemons").", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
                    let res = jb.stopAndRemoveHeadlessDaemon()
                    if res.ok {
                        server.startIfEnabled()
                    }
                    self?.tableView.reloadData()
                    let info = UIAlertController(title: res.ok ? "Removed" : "Error", message: res.message, preferredStyle: .alert)
                    info.addAction(UIAlertAction(title: "OK", style: .default))
                    self?.present(info, animated: true)
                })
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                present(alert, animated: true)
            } else {
                server.syncSharedConfig()
                guard let execPath = Bundle.main.executablePath else { break }
                let dataDir = NXBootstrap.shared().rootURL.path
                server.stop()
                let res = jb.installAndStartHeadlessDaemon(executablePath: execPath, dataDirPath: dataDir)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    server.startIfEnabled()
                    self?.tableView.reloadData()
                    let info = UIAlertController(title: res.ok ? "Headless Daemon Active" : "Daemon Failed", message: res.message, preferredStyle: .alert)
                    info.addAction(UIAlertAction(title: "OK", style: .default))
                    self?.present(info, animated: true)
                }
            }

        default:
            break
        }
    }
}

// MARK: - Built-in Guide Pages (Native Nyxian Theme)

private struct MCPGuideSection {
    let header: String?
    let footer: String?
    let rows: [MCPGuideRow]
}

private struct MCPGuideRow {
    let title: String
    let detail: String?
    let copyValue: String?
    let icon: String?
}

private final class MCPGuideListViewController: NXUITableViewController {
    private struct GuidePage {
        let title: String
        let subtitle: String
        let icon: String
        let sections: [MCPGuideSection]
    }

    private lazy var pages: [GuidePage] = {
        let ip = NXMCPServer.localIPAddress() ?? "127.0.0.1"
        let port = NXMCPServer.shared.port
        let toolCount = NXMCPServer.shared.registeredTools().count
        let snippet = """
        {
          "mcpServers": {
            "nyxian": {
              "command": "python",
              "args": ["<REPO>/Tools/nyxian-mcp/nyxian_mcp.py"],
              "env": {
                "NYXIAN_MCP_URL": "http://\(ip):\(port)/mcp",
                "NYXIAN_MCP_TOKEN": "\(NXMCPServer.shared.token)",
                "NYXIAN_REPO_DIR": "<REPO>"
              }
            }
          }
        }
        """
        return [
            GuidePage(
                title: "Quick Start",
                subtitle: "Connect a new AI chat in 30 seconds",
                icon: "bolt.fill",
                sections: [
                    MCPGuideSection(header: "Steps", footer: nil, rows: [
                        MCPGuideRow(title: "1. Enable MCP Server", detail: "Turn on Enable MCP Server in Settings → MCP Server.", copyValue: nil, icon: "1.circle.fill"),
                        MCPGuideRow(title: "2. Copy AI Setup Prompt", detail: "Tap Copy AI Setup Prompt to copy your URL, token, and all \(toolCount) tools.", copyValue: NXMCPServer.shared.aiFirstRunPrompt(), icon: "2.circle.fill"),
                        MCPGuideRow(title: "3. Paste into AI Chat", detail: "Paste the prompt into Cursor, Claude, or Antigravity—or configure nyxian_mcp.py on your PC.", copyValue: nil, icon: "3.circle.fill"),
                        MCPGuideRow(title: "4. Keep Screen Awake", detail: "Enable Keep Screen Awake during long builds or screenshot testing.", copyValue: nil, icon: "4.circle.fill")
                    ])
                ]
            ),
            GuidePage(
                title: "Wi-Fi, Tailscale & USB",
                subtitle: "Best ways to connect from your PC",
                icon: "network",
                sections: [
                    MCPGuideSection(header: "Wi-Fi / LAN", footer: "Tap to copy endpoint URL", rows: [
                        MCPGuideRow(title: "Local Network Endpoint", detail: "http://\(ip):\(port)/mcp", copyValue: "http://\(ip):\(port)/mcp", icon: "wifi")
                    ]),
                    MCPGuideSection(header: "Tailscale", footer: nil, rows: [
                        MCPGuideRow(title: "Remote Access", detail: "Use your iPhone's Tailscale 100.x.x.x IP on port \(port).", copyValue: nil, icon: "globe")
                    ]),
                    MCPGuideSection(header: "USB Cable (Fastest)", footer: "Tap either row to copy", rows: [
                        MCPGuideRow(title: "Start USB Tunnel", detail: "iproxy \(port) \(port)", copyValue: "iproxy \(port) \(port)", icon: "cable.connector"),
                        MCPGuideRow(title: "Localhost Endpoint", detail: "http://127.0.0.1:\(port)/mcp", copyValue: "http://127.0.0.1:\(port)/mcp", icon: "link")
                    ])
                ]
            ),
            GuidePage(
                title: "PC Bridge Config",
                subtitle: "Unified nyxian_mcp.py setup",
                icon: "desktopcomputer",
                sections: [
                    MCPGuideSection(header: "Client Config (Tap to Copy)", footer: "Includes pc_push_project, pc_pull_project, pc_git_*, device_screenshot, and device_syslog.", rows: [
                        MCPGuideRow(title: "mcp_config.json Snippet", detail: snippet, copyValue: snippet, icon: "doc.on.doc")
                    ])
                ]
            ),
            GuidePage(
                title: "Verify with curl",
                subtitle: "Test health and auth from terminal",
                icon: "terminal.fill",
                sections: [
                    MCPGuideSection(header: "Health Check", footer: "Tap to copy", rows: [
                        MCPGuideRow(title: "GET /health", detail: "curl http://\(ip):\(port)/health", copyValue: "curl http://\(ip):\(port)/health", icon: "heart.text.square.fill")
                    ]),
                    MCPGuideSection(header: "List Tools", footer: "Tap to copy", rows: [
                        MCPGuideRow(
                            title: "POST /mcp (tools/list)",
                            detail: "curl -X POST http://\(ip):\(port)/mcp -H \"Authorization: Bearer \(NXMCPServer.shared.token)\" -H \"Content-Type: application/json\" -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}'",
                            copyValue: "curl -X POST http://\(ip):\(port)/mcp -H \"Authorization: Bearer \(NXMCPServer.shared.token)\" -H \"Content-Type: application/json\" -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}'",
                            icon: "list.bullet.rectangle"
                        )
                    ])
                ]
            ),
            GuidePage(
                title: "Recommended AI Workflows",
                subtitle: "Edit, build, test, reset, and recover",
                icon: "wand.and.stars",
                sections: [
                    MCPGuideSection(header: "Edit → Build → Verify", footer: nil, rows: [
                        MCPGuideRow(title: "1. Sync Code", detail: "pc_push_project, write_file, or patch_file", copyValue: nil, icon: "square.and.pencil"),
                        MCPGuideRow(title: "2. Compile & Install", detail: "build_project (type: \"run\")", copyValue: nil, icon: "hammer.fill"),
                        MCPGuideRow(title: "3. Inspect & Verify", detail: "get_diagnostics, get_build_log, screenshot, read_crash_log", copyValue: nil, icon: "checkmark.seal.fill")
                    ]),
                    MCPGuideSection(header: "Clean-State Testing & Recovery", footer: nil, rows: [
                        MCPGuideRow(title: "Fresh App State", detail: "reset_app_data → restart_app", copyValue: nil, icon: "arrow.counterclockwise"),
                        MCPGuideRow(title: "Stuck Build Recovery", detail: "doctor → clean_cache (project / swift / all)", copyValue: nil, icon: "stethoscope")
                    ])
                ]
            )
        ]
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Setup Guide"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return pages.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let page = pages[indexPath.row]
        cell.imageView?.image = UIImage(systemName: page.icon)
        cell.textLabel?.text = page.title
        cell.textLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        cell.detailTextLabel?.text = page.subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let page = pages[indexPath.row]
        navigationController?.pushViewController(MCPGuideDetailViewController(pageTitle: page.title, sections: page.sections), animated: true)
    }
}

private final class MCPGuideDetailViewController: NXUITableViewController {
    private let pageTitle: String
    private let sectionsData: [MCPGuideSection]

    init(pageTitle: String, sections: [MCPGuideSection]) {
        self.pageTitle = pageTitle
        self.sectionsData = sections
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = pageTitle
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return sectionsData.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sectionsData[section].rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sectionsData[section].header
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return sectionsData[section].footer
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sectionsData[indexPath.section].rows[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if let icon = row.icon {
            cell.imageView?.image = UIImage(systemName: icon)
        }
        cell.textLabel?.text = row.title
        cell.textLabel?.font = .systemFont(ofSize: 15.5, weight: .semibold)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.text = row.detail
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 0
        if row.copyValue != nil {
            cell.accessoryView = UIImageView(image: UIImage(systemName: "doc.on.doc"))
            cell.accessoryView?.tintColor = .secondaryLabel
        } else {
            cell.selectionStyle = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = sectionsData[indexPath.section].rows[indexPath.row]
        if let copyValue = row.copyValue {
            UIPasteboard.general.string = copyValue
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied to clipboard", withDelay: 0.0)
        }
    }
}

// MARK: - Available Tools Browser (Categorized & Native Theme)

private final class MCPToolsViewController: NXUITableViewController, UISearchResultsUpdating {
    private struct ToolGroup {
        let title: String
        let icon: String
        let tools: [[String: Any]]
    }

    private let allTools: [[String: Any]] = NXMCPServer.shared.registeredTools()
    private var groupedTools: [ToolGroup] = []
    private let searchController = UISearchController(searchResultsController: nil)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Available Tools"
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Search tools..."
        navigationItem.searchController = searchController
        definesPresentationContext = true
        rebuildGroups(filter: "")
    }

    private func displayTitle(for rawName: String) -> String {
        return rawName.split(separator: "_").map { part in
            let s = String(part)
            if ["ipa", "url", "dir"].contains(s) { return s.uppercased() }
            return s.capitalized
        }.joined(separator: " ")
    }

    private func category(for toolName: String) -> (title: String, icon: String, order: Int) {
        switch toolName {
        case "list_projects", "create_project", "rename_project", "delete_project", "get_project_config", "update_project_config":
            return ("Projects", "folder.fill", 0)
        case "list_files", "read_file", "write_file", "patch_file", "delete_file", "search_in_project":
            return ("Files & Search", "doc.text.fill", 1)
        case "build_project", "get_build_status", "get_diagnostics", "get_build_log", "clean_cache":
            return ("Build & Diagnostics", "hammer.fill", 2)
        case "install_ipa", "uninstall_app", "launch_app", "kill_app", "restart_app", "reset_app_data", "list_apps", "screenshot", "get_crash_logs", "read_crash_log":
            return ("App Testing & Logs", "iphone", 3)
        default:
            return ("System & Shell", "terminal.fill", 4)
        }
    }

    private func rebuildGroups(filter: String) {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = allTools.filter { tool in
            guard !q.isEmpty else { return true }
            let name = tool["name"] as? String ?? ""
            let desc = tool["description"] as? String ?? ""
            return name.localizedCaseInsensitiveContains(q)
                || displayTitle(for: name).localizedCaseInsensitiveContains(q)
                || desc.localizedCaseInsensitiveContains(q)
        }

        var buckets: [Int: (title: String, icon: String, list: [[String: Any]])] = [:]
        for tool in matching {
            let name = tool["name"] as? String ?? ""
            let cat = category(for: name)
            var current = buckets[cat.order] ?? (cat.title, cat.icon, [])
            current.list.append(tool)
            buckets[cat.order] = current
        }

        groupedTools = buckets.keys.sorted().compactMap { key in
            guard let b = buckets[key] else { return nil }
            return ToolGroup(title: b.title, icon: b.icon, tools: b.list)
        }
        tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) {
        rebuildGroups(filter: searchController.searchBar.text ?? "")
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return groupedTools.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return groupedTools[section].title
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return groupedTools[section].tools.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ToolCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ToolCell")
        let group = groupedTools[indexPath.section]
        let tool = group.tools[indexPath.row]
        let rawName = tool["name"] as? String ?? ""
        let desc = tool["description"] as? String ?? ""
        cell.imageView?.image = UIImage(systemName: group.icon)
        cell.textLabel?.text = displayTitle(for: rawName)
        cell.textLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        cell.detailTextLabel?.text = "\(rawName) — \(desc)"
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 2
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tool = groupedTools[indexPath.section].tools[indexPath.row]
        let rawName = tool["name"] as? String ?? "tool"
        let niceTitle = displayTitle(for: rawName)
        let desc = tool["description"] as? String ?? ""
        let schema = tool["inputSchema"] as? [String: Any] ?? [:]
        let props = schema["properties"] as? [String: [String: Any]] ?? [:]
        let required = Set(schema["required"] as? [String] ?? [])

        var sections: [MCPGuideSection] = [
            MCPGuideSection(header: "Overview", footer: "Tap Tool Identifier to copy", rows: [
                MCPGuideRow(title: niceTitle, detail: desc, copyValue: nil, icon: "info.circle.fill"),
                MCPGuideRow(title: "Tool Identifier", detail: rawName, copyValue: rawName, icon: "tag.fill")
            ])
        ]

        if props.isEmpty {
            sections.append(MCPGuideSection(header: "Parameters", footer: nil, rows: [
                MCPGuideRow(title: "No Parameters Required", detail: "Call with an empty arguments object {}", copyValue: nil, icon: "checkmark.circle")
            ]))
        } else {
            let paramRows = props.keys.sorted().map { key -> MCPGuideRow in
                let info = props[key] ?? [:]
                let type = info["type"] as? String ?? "any"
                let req = required.contains(key) ? "Required • \(type)" : "Optional • \(type)"
                let pDesc = (info["description"] as? String).map { "\n\($0)" } ?? ""
                return MCPGuideRow(title: key, detail: "\(req)\(pDesc)", copyValue: key, icon: required.contains(key) ? "exclamationmark.circle.fill" : "slider.horizontal.3")
            }
            sections.append(MCPGuideSection(header: "Parameters", footer: nil, rows: paramRows))
        }

        var sampleArgs: [String: Any] = [:]
        for key in props.keys.sorted() where required.contains(key) {
            let t = props[key]?["type"] as? String ?? "string"
            sampleArgs[key] = (t == "integer") ? 1 : (t == "boolean" ? true : "<\(key)>")
        }
        let exampleObj: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "tools/call",
            "params": ["name": rawName, "arguments": sampleArgs]
        ]
        if let exData = try? JSONSerialization.data(withJSONObject: exampleObj, options: [.prettyPrinted, .sortedKeys]),
           let exStr = String(data: exData, encoding: .utf8) {
            sections.append(MCPGuideSection(header: "Example Request (Tap to Copy)", footer: nil, rows: [
                MCPGuideRow(title: "JSON-RPC Payload", detail: exStr, copyValue: exStr, icon: "curlybraces")
            ]))
        }

        navigationController?.pushViewController(MCPGuideDetailViewController(pageTitle: niceTitle, sections: sections), animated: true)
    }
}

// MARK: - Debug Logs Viewer (Native Theme)

private final class MCPDebugLogViewController: NXUITableViewController {
    private var logLines: [String] = []

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MCP Debug Logs"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 48

        let refreshBtn = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(refreshLog))
        let shareBtn = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareLog))
        let clearBtn = UIBarButtonItem(image: UIImage(systemName: "trash"), style: .plain, target: self, action: #selector(clearLog))
        clearBtn.tintColor = .systemRed
        navigationItem.rightBarButtonItems = [clearBtn, shareBtn, refreshBtn]

        refreshLog()
    }

    @objc private func refreshLog() {
        let raw = NXMCPServer.shared.readDebugLog()
        logLines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if logLines.isEmpty {
            logLines = ["No debug logs recorded yet."]
        }
        tableView.reloadData()
    }

    @objc private func shareLog() {
        let logText = NXMCPServer.shared.readDebugLog()
        let vc = UIActivityViewController(activityItems: [logText], applicationActivities: nil)
        present(vc, animated: true)
    }

    @objc private func clearLog() {
        NXMCPServer.shared.clearDebugLogs()
        refreshLog()
        NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Debug logs cleared", withDelay: 0.0)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return logLines.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LogCell") ?? UITableViewCell(style: .default, reuseIdentifier: "LogCell")
        cell.textLabel?.text = logLines[indexPath.row]
        cell.textLabel?.font = .systemFont(ofSize: 13.5, weight: .regular)
        cell.textLabel?.numberOfLines = 0
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        UIPasteboard.general.string = logLines[indexPath.row]
        NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied log line", withDelay: 0.0)
    }
}
