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
        return 3
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 2 // Enable MCP Server, Keep Screen Awake
        case 1: return 3 // Status, Endpoint URL, Port
        case 2: return 2 // Copy Bearer Token, Regenerate Token
        default: return 0
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Server"
        case 1: return "Connection"
        case 2: return "Authentication"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "All MCP settings are saved automatically and restored on every app launch."
        case 1:
            if let err = NXMCPServer.shared.lastError {
                return "Last error: \(err)"
            }
            return "Connect from your PC over Wi-Fi, Tailscale, or USB (iproxy \(NXMCPServer.shared.port) \(NXMCPServer.shared.port))."
        case 2:
            return "Include Authorization: Bearer <token> on POST /mcp requests."
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let server = NXMCPServer.shared

        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Enable MCP Server", key: NXMCPServer.enabledKey, defaultValue: false)
            cell.callback = { enabled in
                server.isEnabled = enabled
            }
            return cell

        case (0, 1):
            let cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            cell.configure(title: "Keep Screen Awake", key: NXMCPServer.keepAwakeKey, defaultValue: false)
            cell.callback = { awake in
                server.keepAwake = awake
            }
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
            cell.accessoryType = .none
            return cell

        case (1, 2):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = "Port"
            cell.detailTextLabel?.text = "\(server.port)"
            cell.accessoryType = .disclosureIndicator
            return cell

        case (2, 0):
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            let tok = server.token
            let masked = tok.count > 12 ? "\(tok.prefix(6))...\(tok.suffix(6))" : tok
            cell.textLabel?.text = "Copy Bearer Token"
            cell.detailTextLabel?.text = masked
            cell.detailTextLabel?.textColor = .secondaryLabel
            return cell

        case (2, 1):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Regenerate Token"
            cell.textLabel?.textColor = .systemRed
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
            let url = "http://\(ip):\(server.port)/mcp"
            UIPasteboard.general.string = url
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
            UIPasteboard.general.string = server.token
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Copied Bearer token", withDelay: 0.0)

        case (2, 1):
            let alert = UIAlertController(title: "Regenerate Token?", message: "Existing PC MCP clients will need the new token.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Regenerate", style: .destructive) { _ in
                server.regenerateToken()
                NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Token regenerated", withDelay: 0.0)
            })
            present(alert, animated: true)

        default:
            break
        }
    }
}
