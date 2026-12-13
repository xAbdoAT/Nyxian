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
        return 4
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 3 // Enable, Keep Awake, Debug Logging
        case 1: return 3 // Status, Endpoint URL, Port
        case 2: return 3 // Copy AI Setup Prompt, Copy Bearer Token, Regenerate Token
        case 3: return 3 // Setup Guide, Available Tools, Debug Logs
        default: return 0
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Server"
        case 1: return "Connection"
        case 2: return "Quick Setup & Auth"
        case 3: return "Reference & Logs"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1, let err = NXMCPServer.shared.lastError {
            return "Last error: \(err)"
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
            cell.configure(title: "Debug Logging", key: NXMCPServer.debugLoggingKey, defaultValue: false)
            cell.callback = { enabled in server.isDebugLoggingEnabled = enabled }
            return cell

        case (1, 0):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.textLabel?.text = "Status"
            if server.isRunning {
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

        default:
            break
        }
    }
}

// MARK: - Built-in Guide Pages

private final class MCPGuideListViewController: NXUITableViewController {
    private struct GuidePage {
        let title: String
        let subtitle: String
        let icon: String
        let body: String
    }

    private lazy var pages: [GuidePage] = {
        let ip = NXMCPServer.localIPAddress() ?? "127.0.0.1"
        let port = NXMCPServer.shared.port
        return [
            GuidePage(
                title: "1. Quick Start (First Run)",
                subtitle: "Connect a new AI chat in 30 seconds",
                icon: "bolt.fill",
                body: """
                1. Turn on Enable MCP Server in Settings -> MCP Server.
                2. Tap "Copy AI Setup Prompt" to copy your endpoint URL, Bearer token, and the full list of \(NXMCPServer.shared.registeredTools().count) tools.
                3. Paste that prompt into your AI chat or configure nyxian_mcp.py on your PC.
                4. Keep Nyxian in the foreground (or enable Keep Screen Awake) during long builds and screenshots.
                """
            ),
            GuidePage(
                title: "2. Wi-Fi, Tailscale & USB",
                subtitle: "Choose the fastest way to reach your iPhone",
                icon: "network",
                body: """
                Wi-Fi / LAN:
                Use http://\(ip):\(port)/mcp directly when your PC and iPhone are on the same network.

                Tailscale:
                Use your iPhone's Tailscale 100.x.x.x IP on port \(port) from anywhere.

                USB Cable (Fastest & Most Reliable):
                Run on your PC:
                  iproxy \(port) \(port)
                Then connect to:
                  http://127.0.0.1:\(port)/mcp
                """
            ),
            GuidePage(
                title: "3. PC Bridge Config (nyxian_mcp.py)",
                subtitle: "Unified MCP for Cursor, Claude & Antigravity",
                icon: "desktopcomputer",
                body: """
                Add this to your PC MCP client configuration:

                {
                  "mcpServers": {
                    "nyxian": {
                      "command": "python",
                      "args": ["<REPO>/Tools/nyxian-mcp/nyxian_mcp.py"],
                      "env": {
                        "NYXIAN_MCP_URL": "http://\(ip):\(port)/mcp",
                        "NYXIAN_MCP_TOKEN": "<YOUR_BEARER_TOKEN>",
                        "NYXIAN_REPO_DIR": "<REPO>"
                      }
                    }
                  }
                }

                The PC bridge automatically adds pc_push_project, pc_pull_project, pc_git_status, pc_git_pull, pc_git_push, device_screenshot, and device_syslog alongside Nyxian's on-device tools.
                """
            ),
            GuidePage(
                title: "4. Verify with curl",
                subtitle: "Test health and auth from a terminal",
                icon: "terminal.fill",
                body: """
                Health check (no auth required):
                  curl http://\(ip):\(port)/health

                List tools (requires Bearer token):
                  curl -X POST http://\(ip):\(port)/mcp \\
                    -H "Authorization: Bearer <TOKEN>" \\
                    -H "Content-Type: application/json" \\
                    -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
                """
            ),
            GuidePage(
                title: "5. Recommended AI Workflows",
                subtitle: "Edit, build, test, reset, and recover",
                icon: "wand.and.stars",
                body: """
                Edit -> Build -> Verify Loop:
                  1. pc_push_project or write_file / patch_file
                  2. build_project (type: "run")
                  3. get_diagnostics & get_build_log
                  4. screenshot / get_crash_logs / read_crash_log

                Clean-State App Testing:
                  1. reset_app_data (wipes Documents, Caches, Preferences)
                  2. restart_app (kills and relaunches fresh)

                Stuck Build Recovery:
                  1. doctor (checks free space, SDK, TrollStore, shell)
                  2. clean_cache (scope: "project", "swift", or "all")
                """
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
        cell.detailTextLabel?.text = page.subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let page = pages[indexPath.row]
        navigationController?.pushViewController(MCPTextDetailViewController(pageTitle: page.title, bodyText: page.body), animated: true)
    }
}

private final class MCPTextDetailViewController: UIViewController {
    private let pageTitle: String
    private let bodyText: String
    private let textView = UITextView()

    init(pageTitle: String, bodyText: String) {
        self.pageTitle = pageTitle
        self.bodyText = bodyText
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = pageTitle
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "doc.on.doc"), style: .plain, target: self, action: #selector(copyBody))

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 13.5, weight: .regular)
        textView.text = bodyText
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 24, right: 12)
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func copyBody() {
        UIPasteboard.general.string = bodyText
        NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied to clipboard", withDelay: 0.0)
    }
}

// MARK: - Available Tools Browser

private final class MCPToolsViewController: NXUITableViewController, UISearchResultsUpdating {
    private let allTools: [[String: Any]] = NXMCPServer.shared.registeredTools()
    private var filteredTools: [[String: Any]] = []
    private let searchController = UISearchController(searchResultsController: nil)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Available Tools"
        filteredTools = allTools
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Filter tools..."
        navigationItem.searchController = searchController
        definesPresentationContext = true
    }

    func updateSearchResults(for searchController: UISearchController) {
        let q = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            filteredTools = allTools
        } else {
            filteredTools = allTools.filter {
                let name = $0["name"] as? String ?? ""
                let desc = $0["description"] as? String ?? ""
                return name.localizedCaseInsensitiveContains(q) || desc.localizedCaseInsensitiveContains(q)
            }
        }
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return filteredTools.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ToolCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ToolCell")
        let tool = filteredTools[indexPath.row]
        cell.textLabel?.text = tool["name"] as? String ?? ""
        cell.textLabel?.font = .monospacedSystemFont(ofSize: 15, weight: .semibold)
        cell.detailTextLabel?.text = tool["description"] as? String ?? ""
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 2
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let tool = filteredTools[indexPath.row]
        let name = tool["name"] as? String ?? "Tool"
        let desc = tool["description"] as? String ?? ""
        let schema = tool["inputSchema"] as? [String: Any] ?? [:]
        let props = schema["properties"] as? [String: [String: Any]] ?? [:]
        let required = Set(schema["required"] as? [String] ?? [])

        var lines: [String] = [desc, "", "Parameters:"]
        if props.isEmpty {
            lines.append("  (none)")
        } else {
            for key in props.keys.sorted() {
                let info = props[key] ?? [:]
                let type = info["type"] as? String ?? "any"
                let reqMark = required.contains(key) ? " [required]" : ""
                let pDesc = (info["description"] as? String).map { " - \($0)" } ?? ""
                lines.append("  • \(key) (\(type))\(reqMark)\(pDesc)")
            }
        }
        navigationController?.pushViewController(MCPTextDetailViewController(pageTitle: name, bodyText: lines.joined(separator: "\n")), animated: true)
    }
}

// MARK: - Debug Logs Viewer

private final class MCPDebugLogViewController: UIViewController {
    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MCP Debug Logs"
        view.backgroundColor = .systemBackground

        let refreshBtn = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(refreshLog))
        let shareBtn = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareLog))
        let clearBtn = UIBarButtonItem(image: UIImage(systemName: "trash"), style: .plain, target: self, action: #selector(clearLog))
        clearBtn.tintColor = .systemRed
        navigationItem.rightBarButtonItems = [clearBtn, shareBtn, refreshBtn]

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 20, right: 10)
        view.addSubview(textView)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        refreshLog()
    }

    @objc private func refreshLog() {
        textView.text = NXMCPServer.shared.readDebugLog()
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
}
