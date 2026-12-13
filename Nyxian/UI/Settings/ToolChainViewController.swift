/*
 SPDX-License-Identifier: LicenseRef-EPSL-1.1

 Copyright (C) 2025 - 2026 emexlab

 This file is part of Nyxian.

 Licensed under the emexLabs Public Source License, version 1.1
 (EPSL 1.1).

 Private use and modification are permitted under the license.
 Redistribution of source or binaries, modified or unmodified,
 requires prior written permission from emexLabs.

 External deployment is subject to the source-availability
 requirements and other conditions of the license.

 Provided "AS IS", without warranty, to the extent permitted by law.

 See LICENSE for the full license terms.
*/

import UIKit
import CoreCompiler

class ToolChainViewController: NXUITableViewController, URLSessionDownloadDelegate {
    private var sdkDownloadSession: URLSession?
    private var sdkDownloadTask: URLSessionDownloadTask?
    private var sdkProgressAlert: UIAlertController?
    private var sdkProgressView: UIProgressView?
    private var sdkFallbackAttempted = false
    private var sdkStatusTimer: Timer?
    private var lastKnownSDKInstalled = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        tableView.register(ToggleTableCell.self, forCellReuseIdentifier: ToggleTableCell.reuseIdentifier)
        
        self.title = "Toolchain"
        
        self.tableView.translatesAutoresizingMaskIntoConstraints = false
        self.tableView.rowHeight = UITableView.automaticDimension
        lastKnownSDKInstalled = FileManager.default.fileExists(atPath: NXBootstrap.shared().sdkURL.path)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshSDKStatusIfNeeded()
        if !lastKnownSDKInstalled {
            sdkStatusTimer?.invalidate()
            sdkStatusTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                self?.refreshSDKStatusIfNeeded()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sdkStatusTimer?.invalidate()
        sdkStatusTimer = nil
    }

    private func refreshSDKStatusIfNeeded() {
        let installed = FileManager.default.fileExists(atPath: NXBootstrap.shared().sdkURL.path)
        if installed != lastKnownSDKInstalled {
            lastKnownSDKInstalled = installed
            tableView.reloadSections(IndexSet(integer: 4), with: .automatic)
        }
        if installed {
            sdkStatusTimer?.invalidate()
            sdkStatusTimer = nil
        }
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return 6
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 4 || section == 5 { return 2 }
        return 1
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "An incremental build compiles only the parts of the code that have changed, reducing build times by avoiding a full rebuild of the entire project."
        case 1:
            return "Using a remote daemon process means that Nyxian does not compile the code directly, it hands it over to a remote daemon process that still runs on your device, which means that if LLVM crashes it will not take Nyxian with it and also it would gurantee that the memory is destroyed after compilation and no broken LLVM state is still present."
        case 2:
            return "Threading in compilation refers to the compiler's ability to perform tasks in parallel like parsing, code generation, and optimization across multiple CPU threads to speed up the build process."
        case 3:
            if NXTrollStoreSupport.isTrollStoreAvailable() {
                return "When enabled, built apps are signed with ldid and installed directly to the Home Screen via TrollStore. When disabled, Nyxian uses certificate signing and the virtual container."
            } else {
                return "TrollStore was not detected on this device. Nyxian is using certificate signing and the virtual container."
            }
        case 4:
            return "Downloads the iOS SDK (iPhoneOS27.0.sdk) hosted on GitHub with live progress so the app stays lightweight and never appears frozen."
        case 5:
            return "This clears caches that were created for performance."
        default:
            return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Features"
        case 3:
            return "Install Mode"
        case 4:
            return "SDK & Dependencies"
        case 5:
            return "Actions"
        default:
            return nil
        }
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: UITableViewCell
        
        switch indexPath.section {
        case 0:
            cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            (cell as! ToggleTableCell).configure(title: "Incremental Build", key: "LDEIncrementalBuild", defaultValue: true)
            break
        case 1:
            cell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            (cell as! ToggleTableCell).configure(title: "Remote Compilation Daemon", key: "LDERemoteCompileService", defaultValue: true)
            break
        case 2:
            let optimCpuCount: Int = (Int)(CCGetMaximumPerformanceCores())
            cell = StepperTableCell(title: "Threads", key: "cputhreads", defaultValue: optimCpuCount, minValue: 1, maxValue: optimCpuCount)
            break
        case 3:
            let toggleCell = tableView.dequeueReusableCell(withIdentifier: ToggleTableCell.reuseIdentifier, for: indexPath) as! ToggleTableCell
            let tsAvailable = NXTrollStoreSupport.isTrollStoreAvailable()
            toggleCell.configure(title: "Use TrollStore Installer", key: "LDEUseTrollStoreInstall", defaultValue: tsAvailable)
            if !tsAvailable {
                toggleCell.toggle.isOn = false
                toggleCell.toggle.isEnabled = false
                toggleCell.textLabel?.textColor = .secondaryLabel
                toggleCell.isUserInteractionEnabled = false
            } else {
                toggleCell.toggle.isEnabled = true
                toggleCell.textLabel?.textColor = .label
                toggleCell.isUserInteractionEnabled = true
            }
            cell = toggleCell
            break
        case 4:
            if indexPath.row == 0 {
                let statusCell = UITableViewCell(style: .value1, reuseIdentifier: nil)
                statusCell.selectionStyle = .none
                statusCell.textLabel?.text = "iOS SDK Status"
                let sdkInstalled = FileManager.default.fileExists(atPath: NXBootstrap.shared().sdkURL.path)
                statusCell.detailTextLabel?.text = sdkInstalled ? "Installed" : "Not Installed"
                statusCell.detailTextLabel?.textColor = sdkInstalled ? .systemGreen : .systemOrange
                cell = statusCell
            } else {
                let dlCell = UITableViewCell()
                dlCell.textLabel?.text = "Download / Reinstall iOS SDK"
                dlCell.textLabel?.textColor = .systemBlue
                cell = dlCell
            }
            break
        default:
            switch(indexPath.row) {
            case 0:
                cell = UITableViewCell()
                cell.textLabel?.text = "Clear Module Cache"
                break
            default:
                cell = UITableViewCell()
                cell.textLabel?.text = "Clear Project Cache"
                break
            }
            break
        }
        
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section == 4 && indexPath.row == 1 {
            startSDKDownload(useFallback: false)
        } else if(indexPath.section == 5) {
            // TODO: use the indication popup for cache clearing
            switch(indexPath.row) {
            case 0:
                NXBootstrap.shared().clear(NXBootstrap.shared().swiftModuleCacheURL)
                break
            default:
                NXBootstrap.shared().clear(NXBootstrap.shared().cacheURL)
                break
            }
            try? FileManager.default.removeItem(at: NXBootstrap.shared().swiftModuleCacheURL)
        }
        tableView.deselectRow(at: indexPath, animated: true)
    }

    private func startSDKDownload(useFallback: Bool) {
        sdkFallbackAttempted = useFallback
        let urlString = useFallback
            ? "https://nyxian.app/bootstrap/iPhoneOS27.0.sdk.zip"
            : "https://github.com/xAbdoAT/Nyxian/releases/download/dependencies/iPhoneOS27.0.sdk.zip"
        guard let url = URL(string: urlString) else { return }

        let alert = UIAlertController(title: "Downloading iOS SDK", message: "Connecting...\n\n", preferredStyle: .alert)
        let progressView = UIProgressView(progressViewStyle: .default)
        progressView.translatesAutoresizingMaskIntoConstraints = false
        alert.view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.leadingAnchor.constraint(equalTo: alert.view.leadingAnchor, constant: 20),
            progressView.trailingAnchor.constraint(equalTo: alert.view.trailingAnchor, constant: -20),
            progressView.bottomAnchor.constraint(equalTo: alert.view.bottomAnchor, constant: -54)
        ])
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.sdkDownloadTask?.cancel()
            self?.sdkDownloadSession?.invalidateAndCancel()
        })

        sdkProgressAlert = alert
        sdkProgressView = progressView
        present(alert, animated: true)

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        sdkDownloadSession = session
        sdkDownloadTask = session.downloadTask(with: url)
        sdkDownloadTask?.resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            let progress = Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)
            sdkProgressView?.setProgress(progress, animated: true)
            let mbDone = Double(totalBytesWritten) / (1024 * 1024)
            let mbTotal = Double(totalBytesExpectedToWrite) / (1024 * 1024)
            sdkProgressAlert?.message = String(format: "%.1f MB / %.1f MB (%d%%)\n\n", mbDone, mbTotal, Int(progress * 100))
        } else {
            let mbDone = Double(totalBytesWritten) / (1024 * 1024)
            sdkProgressAlert?.message = String(format: "Downloaded %.1f MB...\n\n", mbDone)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let httpResp = downloadTask.response as? HTTPURLResponse, httpResp.statusCode >= 400 {
            sdkDownloadSession?.finishTasksAndInvalidate()
            if !sdkFallbackAttempted {
                sdkProgressAlert?.dismiss(animated: false) { [weak self] in
                    self?.startSDKDownload(useFallback: true)
                }
            } else {
                sdkProgressAlert?.dismiss(animated: true) {
                    NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Failed to download SDK (HTTP \(httpResp.statusCode))", withDelay: 0.0)
                }
            }
            return
        }

        sdkProgressAlert?.message = "Extracting iPhoneOS27.0.sdk...\n\n"
        sdkProgressView?.setProgress(1.0, animated: true)

        let tempZip = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sdk_settings_download.zip")
        try? FileManager.default.removeItem(at: tempZip)
        do {
            try FileManager.default.moveItem(at: location, to: tempZip)
        } catch {
            sdkProgressAlert?.dismiss(animated: true) {
                NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: error.localizedDescription, withDelay: 0.0)
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let bootstrap = NXBootstrap.shared()
            let sdkRoot = bootstrap.rootURL.appendingPathComponent("SDK")
            try? FileManager.default.removeItem(at: sdkRoot)
            try? FileManager.default.removeItem(at: bootstrap.swiftModuleCacheURL)
            try? FileManager.default.createDirectory(at: sdkRoot, withIntermediateDirectories: true)

            let ok = unzipArchiveAtPath(tempZip.path, sdkRoot.path)
            try? FileManager.default.removeItem(at: tempZip)

            if ok {
                let targetName = bootstrap.sdkURL.lastPathComponent
                for name in ["iPhoneOS26.2.sdk", "iPhoneOS26.4.1.sdk", "iPhoneOS26.4.sdk", "iPhoneOS26.5.sdk"] {
                    let symURL = sdkRoot.appendingPathComponent(name)
                    try? FileManager.default.createSymbolicLink(atPath: symURL.path, withDestinationPath: targetName)
                }
                try? FileManager.default.createDirectory(at: bootstrap.swiftModuleCacheURL, withIntermediateDirectories: false)
                ForkSDKPatches.apply(force: true)
            }

            DispatchQueue.main.async {
                self?.sdkDownloadSession?.finishTasksAndInvalidate()
                self?.sdkProgressAlert?.dismiss(animated: true) {
                    self?.tableView.reloadSections(IndexSet(integer: 4), with: .automatic)
                    if ok {
                        NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "iOS SDK installed successfully", withDelay: 0.0)
                    } else {
                        NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Failed to extract iOS SDK", withDelay: 0.0)
                    }
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as NSError?, error.code != NSURLErrorCancelled else { return }
        sdkDownloadSession?.finishTasksAndInvalidate()
        if !sdkFallbackAttempted {
            sdkProgressAlert?.dismiss(animated: false) { [weak self] in
                self?.startSDKDownload(useFallback: true)
            }
        } else {
            sdkProgressAlert?.dismiss(animated: true) {
                NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: error.localizedDescription, withDelay: 0.0)
            }
        }
    }
}
