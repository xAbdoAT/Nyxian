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
import UniformTypeIdentifiers

class FileListViewController: NXUITableViewController, UIDocumentPickerDelegate {
    let project: NXProject?
    let path: String
    var entries: [FileListEntry]
    let isSublink: Bool
    let isReadOnly: Bool
    var isSelecting: Bool = false
    var selectedPaths: Set<String> = []
    
    var observation: NSKeyValueObservation?

    init(isSublink: Bool = false,
         project: NXProject?,
         path: String? = nil,
         isReadOnly: Bool = false) {
        self.isReadOnly = isReadOnly
        self.project = project
        
        if let project = project {
            NXUser.shared().projectName = project.projectConfig.displayName
            self.path = path ?? project.url.path
        } else {
            self.path = path ?? ""
        }
        
        self.entries = FileListEntry.getEntries(ofPath: self.path)
        self.isSublink = isSublink
        super.init(style: .insetGrouped)
        
        self.refreshControl = UIRefreshControl()
        self.refreshControl?.addTarget(self, action: #selector(performRefresh), for: .valueChanged)
    }
    
    init(isSublink: Bool = false,
         path: String,
         isReadOnly: Bool = false)
    {
        self.project = nil
        self.path = path
        self.entries = FileListEntry.getEntries(ofPath: self.path)
        self.isSublink = isSublink
        self.isReadOnly = isReadOnly
        super.init(style: .insetGrouped)
        
        self.refreshControl = UIRefreshControl()
        self.refreshControl?.addTarget(self, action: #selector(performRefresh), for: .valueChanged)
    }
    
    @objc func performRefresh() {
        if !self.isSublink, let project = self.project {
            if project.reload() {
                self.title = project.projectConfig.displayName
            }
        }
        
        self.entries = FileListEntry.getEntries(ofPath: self.path)
        self.refreshControl?.endRefreshing()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.tableView.visibleCells.forEach { cell in
                cell.alpha = 0
            }
            
            self.tableView.reloadData()
            
            self.tableView.layoutIfNeeded()
            
            guard let visibleCells = self.tableView.visibleCells as? [FileListCell] else { return }
            
            visibleCells.forEach { cell in
                cell.transform = CGAffineTransform(translationX: -30, y: 0)
                cell.alpha = 0
            }
            
            for (index, cell) in visibleCells.enumerated() {
                let delay = Double(index) * 0.02
                UIView.animate(withDuration: 0.6, delay: delay, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5, options: [.curveEaseOut], animations: {
                    cell.transform = .identity
                    cell.alpha = 1
                })
            }
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.tableView.register(FileListCell.self, forCellReuseIdentifier: FileListCell.reuseIdentifier)
        
        if let project = self.project {
            if !self.isSublink {
                observation = project.observe(\.projectConfig.dictionary, options: [.new, .old]) { [weak self] project, change in
                    DispatchQueue.main.async {
                        self?.title = project.projectConfig.displayName
                    }
                }
                self.title = project.projectConfig.displayName
            } else {
                self.title = URL(fileURLWithPath: self.path).lastPathComponent
            }
        } else {
            self.title = URL(fileURLWithPath: self.path).lastPathComponent
        }
        
        if UIDevice.current.userInterfaceIdiom == .pad, !self.isSublink {
            self.navigationItem.setLeftBarButton(UIBarButtonItem(primaryAction: UIAction(title: "Close") { [weak self] _ in
                guard let self = self else { return }
                UserDefaults.standard.set(nil, forKey: "LDELastProjectSelected")
                self.dismiss(animated: true)
            }), animated: false)
        }
        
        if !self.isReadOnly {
            if #available(iOS 26.0, *) {
                self.navigationItem.setRightBarButton(UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle.fill"), primaryAction: nil, menu: generateMenu()), animated: false)
            } else {
                self.navigationItem.setRightBarButton(UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), primaryAction: nil, menu: generateMenu()), animated: false)
            }
        }
    }

    @objc func toggleSelectionMode() {
        isSelecting.toggle()
        selectedPaths.removeAll()

        tableView.allowsMultipleSelection = isSelecting

        navigationItem.rightBarButtonItem?.isEnabled = !isSelecting

        if isSelecting {
            let deleteButton = UIBarButtonItem(title: "Delete", style: .plain, target: self, action: #selector(deleteSelected))
            deleteButton.tintColor = .systemRed
            let copyButton = UIBarButtonItem(title: "Copy", style: .plain, target: self, action: #selector(copySelected))
            let pasteButton = UIBarButtonItem(title: "Paste", style: .plain, target: self, action: #selector(pasteSelected))
            pasteButton.isEnabled = !PasteBoardServices.paths.isEmpty
            let shareButton = UIBarButtonItem(title: "Share", style: .plain, target: self, action: #selector(shareSelected))
            let selectAllTitle = (selectedPaths.count == entries.count && !entries.isEmpty) ? "None" : "All"
            let selectAllButton = UIBarButtonItem(title: selectAllTitle, style: .plain, target: self, action: #selector(toggleSelectAll))
            let spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
            
            setToolbarItems([deleteButton, spacer, copyButton, spacer, pasteButton, spacer, shareButton, spacer, selectAllButton], animated: true)
            navigationController?.setToolbarHidden(false, animated: true)
            tabBarController?.tabBar.isHidden = true
            
            let doneButton = UIBarButtonItem(title: "Done", style: .plain, target: self, action: #selector(toggleSelectionMode))
            navigationItem.setLeftBarButton(doneButton, animated: true)
            self.refreshControl = nil
        } else {
            setToolbarItems(nil, animated: true)
            navigationController?.setToolbarHidden(true, animated: true)
            tabBarController?.tabBar.isHidden = false
            
            if UIDevice.current.userInterfaceIdiom == .pad,
               !self.isSublink {
                self.navigationItem.setLeftBarButton(UIBarButtonItem(primaryAction: UIAction(title: "Close") { [weak self] _ in
                    guard let self = self else { return }
                    UserDefaults.standard.set(nil, forKey: "LDELastProjectSelected")
                    self.dismiss(animated: true)
                }), animated: true)
            } else {
                navigationItem.setLeftBarButton(nil, animated: true)
            }
            
            self.refreshControl = UIRefreshControl()
            self.refreshControl?.addTarget(self, action: #selector(performRefresh), for: .valueChanged)
            tableView.reloadData()
        }
    }

    @objc func deleteSelected() {
        guard !selectedPaths.isEmpty else { return }

        let alert = UIAlertController(
            title: "Delete \(selectedPaths.count) item\(selectedPaths.count == 1 ? "" : "s")?",
            message: "This action cannot be undone.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self = self else { return }

            for path in self.selectedPaths {
                let fileUrl = URL(fileURLWithPath: path)
                if ((try? FileManager.default.removeItem(at: fileUrl)) != nil), let project = self.project {
                    let database: DebugDatabase = DebugDatabase.getDatabase(ofPath: project.cacheURL.appendingPathComponent("debug.json").path)
                    NotificationCenter.default.post(name: Notification.Name("FileListAct"), object: ["close", fileUrl.path])
                    database.removeFileDebug(ofPath: fileUrl.path)
                    database.saveDatabase(toPath: project.cacheURL.appendingPathComponent("debug.json").path)
                } else {
                    try? FileManager.default.removeItem(atPath: path)
                }
            }

            self.entries.removeAll { self.selectedPaths.contains($0.path) }
            self.selectedPaths.removeAll()
            self.tableView.reloadData()
            self.toggleSelectionMode()
        })

        present(alert, animated: true)
    }

    @objc func shareSelected() {
        guard !selectedPaths.isEmpty else { return }
        let urls = selectedPaths.map { URL(fileURLWithPath: $0) }
        let activityVC = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        activityVC.modalPresentationStyle = .popover
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY, width: 0, height: 0)
            popover.permittedArrowDirections = .down
        }
        present(activityVC, animated: true)
    }

    @objc func copySelected() {
        PasteBoardServices.copy(mode: .copy, paths:selectedPaths)
        toggleSelectionMode()
    }

    @objc func pasteSelected() {
        PasteBoardServices.paste(path: self.path) { [weak self] _ in
            DispatchQueue.main.async {
                self?.performRefresh()
            }
        }
        toggleSelectionMode()
    }

    @objc func toggleSelectAll() {
        if selectedPaths.count == entries.count {
            selectedPaths.removeAll()
            for row in 0..<entries.count {
                tableView.deselectRow(at: IndexPath(row: row, section: 0), animated: false)
            }
        } else {
            selectedPaths = Set(entries.map { $0.path })
            for row in 0..<entries.count {
                tableView.selectRow(at: IndexPath(row: row, section: 0), animated: false, scrollPosition: .none)
            }
        }
        if let items = toolbarItems, let last = items.last {
            last.title = (selectedPaths.count == entries.count && !entries.isEmpty) ? "None" : "All"
        }
    }

    func createEntry(mode: FileListEntry.FileListEntryType) {
        let alert: UIAlertController = UIAlertController(
            title: "Create \((mode == .file) ? "File" : "Folder")",
            message: nil,
            preferredStyle: .alert
        )
        
        alert.addTextField { textField in
            textField.placeholder = "Name"
        }
        
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Submit", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let destination: URL = URL(fileURLWithPath: self.path).appendingPathComponent(alert.textFields![0].text ?? "")
            
            var isDirectory: ObjCBool = ObjCBool(false)
            if FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory) {
                self.presentConfirmationAlert(
                    title: mode == .dir ? "Error" : "Warning",
                    message: "\(isDirectory.boolValue ? "Folder" : "File") with the name \"\(destination.lastPathComponent)\" already exists. \(!isDirectory.boolValue ? "" : "Folders cannot be removed!")",
                    confirmTitle: "Overwrite",
                    confirmStyle: .destructive,
                    confirmHandler: {
                        try? String(NXUser.shared().generateFileCreationContent(forName: destination.lastPathComponent)).write(to: destination, atomically: true, encoding: .utf8)
                        self.replaceFile(destination: destination)
                    },
                    addHandler: mode == .file && !isDirectory.boolValue
                )
            } else {
                if mode == .file {
                    try? String(NXUser.shared().generateFileCreationContent(forName: destination.lastPathComponent)).write(to: destination, atomically: true, encoding: .utf8)
                } else {
                    try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
                }
                self.addFile(destination: destination)
            }
        })
        
        self.present(alert, animated: true)
    }
    
    func generateMenu() -> UIMenu {
        var rootMenuChildren: [UIMenu] = []
        
        // Project Roots Menu in case its the root of the project obviously
        if !self.isSublink, UIDevice.current.userInterfaceIdiom != .pad, let project = self.project {
            var projectMenuElements: [UIMenuElement] = []
            if !NXApplicationState.extensionLessMode || NXTrollStoreSupport.useTrollStoreMode() {
                projectMenuElements.append(UIAction(title: "Run", image: UIImage(systemName: "play.fill"), handler: { [weak self] _ in
                    guard let self = self else { return }
                    buildProjectWithArgumentUI(targetViewController: self, project: project, buildType: .run) { result, execPath in
                        if result {
                            if project.projectConfig.schemeKind == .app {
                                if !NXTrollStoreSupport.useTrollStoreMode() {
                                    PEProcessManager.shared().spawnProcess(withBundleIdentifier: project.projectConfig.bundleid, withItems: [:], withKernelSurfaceProcess: nil, doRestartIfRunning: true)
                                }
                            } else if project.projectConfig.schemeKind == .utility, let execPath = execPath {
                                let terminalSession: NXWindowSessionTerminal = NXWindowSessionTerminal(utilityPath: execPath)
                                NXWindowServer.shared().openWindow(with: terminalSession, withCompletion: nil)
                            }
                        }
                    }
                }))
            }
            projectMenuElements.append(UIAction(title: "Export", image: UIImage(systemName: "archivebox.fill"), handler: { [weak self] _ in
                guard let self = self else { return }
                buildProjectWithArgumentUI(targetViewController: self, project: project, buildType: .export)
            }))
            projectMenuElements.append(UIAction(title: "Issue Navigator", image: UIImage(systemName: "exclamationmark.triangle.fill"), handler: { [weak self] _ in
                guard let self = self else { return }
                let loggerView = UINavigationController(rootViewController: UIDebugViewController(project: project))
                loggerView.modalPresentationStyle = .formSheet
                self.present(loggerView, animated: true)
            }))
            
            rootMenuChildren.append({
                return UIMenu(title: "Project", options: [.displayAsPalette, .displayInline], children: projectMenuElements.reversed())
            }())
        }
        
        if !self.isSublink {
            rootMenuChildren.append(UIMenu(title: "Navigation", options: [.displayInline], children: [
                UIAction(
                    title: "Open Quickly",
                    image: UIImage(systemName: "bolt.fill")
                ) { [weak self] _ in
                    self?.presentQuickOpen()
                },
                UIAction(
                    title: "Search in Project",
                    image: UIImage(systemName: "magnifyingglass")
                ) { [weak self] _ in
                    self?.presentSearchInProject()
                }
            ]))
            rootMenuChildren.append(UIMenu(title: "System", options: [.displayInline], children: [
                UIAction(
                    title: "Browse SDK",
                    image: UIImage(systemName: "books.vertical.fill")
                ) { [weak self] _ in
                    guard let self = self else { return }
                    let fileVC = FileListViewController(
                        isSublink: true,
                        project: project,
                        path: NXBootstrap.shared().sdkURL.path,
                        isReadOnly: true
                    )
                    self.navigationController?.pushViewController(fileVC, animated: true)
                },
                UIAction(
                    title: "Browse Cache",
                    image: UIImage(systemName: "folder.fill.badge.person.crop")
                ) { [weak self] _ in
                    guard let self = self else { return }
                    let fileVC = FileListViewController(
                        isSublink: true,
                        project: project,
                        path: project?.cacheURL.path ?? "",
                        isReadOnly: true
                    )
                    self.navigationController?.pushViewController(fileVC, animated: true)
                },
                UIAction(
                    title: "Configure",
                    image: UIImage(systemName: "folder.fill.badge.gearshape")
                ) { [weak self] _ in
                    guard let self = self else { return }
                    guard let project = self.project else { return }
                    let vc: ProjectConfigViewController = ProjectConfigViewController(project: project)
                    let nvc: UINavigationController = UINavigationController(rootViewController: vc)
                    nvc.modalPresentationStyle = .formSheet
                    nvc.isModalInPresentation = true
                    self.present(nvc, animated: true)
                }
            ]))
        }
        
        if !isReadOnly {
            // The generic file system menu
            var fileMenuElements: [UIMenuElement] = []
            var createMenuElements: [UIMenuElement] = []
            createMenuElements.append(UIAction(title: "File", image: UIImage(systemName: "doc.fill"), handler: { [weak self] _ in
                guard let self = self else { return }
                self.createEntry(mode: .file)
            }))
            createMenuElements.append(UIAction(title: "Folder", image: UIImage(systemName: "folder.fill"), handler: { [weak self] _ in
                guard let self = self else { return }
                self.createEntry(mode: .dir)
            }))
            fileMenuElements.append(UIMenu(title: "New", image: UIImage(systemName: "plus.circle.fill"), children: createMenuElements))
            fileMenuElements.append(UIAction(title: "Paste", image: UIImage(systemName: "list.bullet.clipboard.fill"), handler: { [weak self] _ in
                guard let self = self else { return }
                PasteBoardServices.paste(path: self.path) { file in
                    self.addFile(destination: file)
                }
            }))
            fileMenuElements.append(UIAction(title: "Import", image: UIImage(systemName: "square.and.arrow.down.fill")) { [weak self] _ in
                guard let self = self else { return }
                let documentPicker: UIDocumentPickerViewController = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
                documentPicker.allowsMultipleSelection = true
                documentPicker.modalPresentationStyle = .formSheet
                documentPicker.delegate = self
                self.present(documentPicker, animated: true)
            })
            fileMenuElements.append(UIAction(title: "Select", image: UIImage(systemName: "checkmark.circle.fill")) { [weak self] _ in
                guard let self = self else { return }
                self.toggleSelectionMode()
            })

            rootMenuChildren.append(UIMenu(title: "File", options: [.displayInline], children: fileMenuElements))
        }
        
        return UIMenu(children: rootMenuChildren)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        // TODO: Add handling for overwrite and stuff... like keep,rename,overwrite. We also should merge these functions as thats the 3rd time copying those.
        for url in urls {
            let fileName: String = url.lastPathComponent
            let destination: URL = URL(fileURLWithPath: self.path).appendingPathComponent(fileName)
            
            do {
                try FileManager.default.moveItem(at: url, to: destination)
                replaceOrAddFile(destination: destination)
            } catch {
                print(error.localizedDescription)
            }
        }
    }
    
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        if isSelecting { return nil }

        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] suggestedActions in
            guard let self = self else { return UIMenu() }
            
            let getInfoAction = UIAction(title: "Get Info", image: UIImage(systemName: "info")) { [weak self] action in
                guard let self = self else { return }
                do {
                    let nav: UINavigationController = UINavigationController(rootViewController: try FileInfoViewController(fileEntry: self.entries[indexPath.row]))
                    nav.modalPresentationStyle = .formSheet
                    self.present(nav, animated: true)
                } catch {
                    NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Error Opening File Info View: \(error.localizedDescription)", withDelay: 0.0)
                }
            }
            
            let copyAction = UIAction(title: "Copy", image: UIImage(systemName: "document.on.clipboard")) { [weak self] action in
                guard let self = self else { return }
                PasteBoardServices.copy(mode: .copy, paths: [self.entries[indexPath.row].path])
            }
            let moveAction = UIAction(title: "Move", image: UIImage(systemName: "arrow.right")) { [weak self] action in
                guard let self = self else { return }
                let entry = self.entries[indexPath.row]
                PasteBoardServices.onMove = { [weak self] in
                    guard let self = self else { return }
                    self.entries.removeAll(where: { $0.path == entry.path })
                    self.tableView.deleteRows(at: [indexPath], with: .automatic)
                }
                PasteBoardServices.copy(mode: .move, paths: [entry.path])
            }
            let renameAction = UIAction(title: "Rename", image: UIImage(systemName: "rectangle.and.pencil.and.ellipsis")) { [weak self] action in
                guard let self = self else { return }
                let entry: FileListEntry = self.entries[indexPath.row]
                
                let alert: UIAlertController = UIAlertController(
                    title: "Rename \(entry.type == .dir ? "Folder" : "File")",
                    message: nil,
                    preferredStyle: .alert
                )
                
                alert.addTextField { textField in
                    textField.placeholder = "Filename"
                    textField.text = entry.name
                }
                
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Rename", style: .default, handler: { [weak self] _ in
                    guard let self = self else { return }
                    let newName = alert.textFields![0].text ?? "0"
                    try? FileManager.default.moveItem(atPath: "\(self.path)/\(entry.name)", toPath: "\(self.path)/\(newName)")
                    
                    if let masterIndex = self.entries.firstIndex(where: { $0.path == entry.path }) {
                        self.entries.remove(at: masterIndex)
                        self.entries.append(FileListEntry.getEntry(ofPath: "\(self.path)/\(newName)"))
                    }
                    self.tableView.reloadData()
                }))
                
                self.present(alert, animated: true)
            }
            let shareAction = UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up.fill")) { [weak self] action in
                guard let self = self else { return }
                let entry: FileListEntry = self.entries[indexPath.row]
                share(url: URL(fileURLWithPath: "\(self.path)/\(entry.name)"), remove: false)
            }
            let deleteAction = UIAction(title: "Remove", image: UIImage(systemName: "trash.fill"), attributes: .destructive) { [weak self] action in
                guard let self = self else { return }
                let entry = self.entries[indexPath.row]
                let fileUrl: URL = URL(fileURLWithPath: "\(self.path)/\(entry.name)")
                if ((try? FileManager.default.removeItem(at: fileUrl)) != nil) {
                    if let project = self.project {
                        let database: DebugDatabase = DebugDatabase.getDatabase(ofPath: project.cacheURL.appendingPathComponent("debug.json").path)
                        NotificationCenter.default.post(name: Notification.Name("FileListAct"), object: ["close",fileUrl.path])
                        database.removeFileDebug(ofPath: fileUrl.path)
                        database.saveDatabase(toPath: project.cacheURL.appendingPathComponent("debug.json").path)
                    }
                    if let masterIndex = self.entries.firstIndex(where: { $0.path == entry.path }) {
                        self.entries.remove(at: masterIndex)
                    }
                    self.tableView.deleteRows(at: [indexPath], with: .automatic)
                }
            }
            
            var children: [UIMenu] = []
            children.append(UIMenu(options: .displayInline, children: [getInfoAction]))
            children.append(UIMenu(options: .displayInline, children: self.isReadOnly ? [copyAction] : [copyAction, moveAction, renameAction]))
            children.append(UIMenu(options: .displayInline, children: [shareAction]))
            if !self.isReadOnly {
                children.append(UIMenu(options: .displayInline, children: [deleteAction]))
            }
            return UIMenu(children: children)
        }
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return entries.count
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if isSelecting {
            selectedPaths.insert(entries[indexPath.row].path)
            tableView.cellForRow(at: indexPath)?.accessoryType = .checkmark
            return
        }
        
        self.tableView.deselectRow(at: indexPath, animated: true)
        
        guard !self.navigationItem.hidesBackButton,
              self.navigationItem.leftBarButtonItem?.isEnabled ?? true else {
            return
        }
        
        let fileListEntry: FileListEntry = entries[indexPath.row]
        
        switch(fileListEntry.type) {
        case .dir:
            let fileVC = FileListViewController(isSublink: true, project: project, path: fileListEntry.path, isReadOnly: self.isReadOnly)
            self.navigationController?.pushViewController(fileVC, animated: true)
            break
        case .file:
            if ["zip","ipa"].contains(URL(fileURLWithPath: fileListEntry.path).pathExtension)  {
                let folder: URL = PasteBoardServices.resolvedDestinationURL(for: (fileListEntry.path as NSString).lastPathComponent, inDirectory: self.path)
                if ((try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil) {
                    if(unzipArchiveAtPath(fileListEntry.path, folder.path)) {
                        self.entries.append(FileListEntry.getEntry(ofPath: folder.path))
                        self.tableView.reloadData()
                    } else {
                        NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Failed to unzip \(fileListEntry.path)", withDelay: 0.0)
                    }
                }
            } else if ["png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "heic", "heif", "tiff", "tif"].contains(URL(fileURLWithPath: fileListEntry.path).pathExtension.lowercased()) {
                let previewVC = ImagePreviewViewController(fileURL: URL(fileURLWithPath: fileListEntry.path))
                let nav = UINavigationController(rootViewController: previewVC)
                nav.modalPresentationStyle = .overFullScreen
                nav.modalTransitionStyle = .crossDissolve
                self.present(nav, animated: true)
            } else {
                if NXApplicationState.fileListRequiresToSendRequests {
                    NotificationCenter.default.post(name: Notification.Name("FileListAct"), object: ["open",fileListEntry.path,"0","0",self.isReadOnly ? "1" : "0"])
                } else {
                    guard let codeEditor = CodeEditorViewController(project: project, url: URL(fileURLWithPath: fileListEntry.path), isReadOnly: self.isReadOnly) else {
                        return
                    }
                    let fileVC = UINavigationController(rootViewController: codeEditor)
                    fileVC.modalPresentationStyle = .overFullScreen
                    self.present(fileVC, animated: true)
                }
            }
        }
    }

    override func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        if isSelecting {
            selectedPaths.remove(entries[indexPath.row].path)
            
            tableView.cellForRow(at: indexPath)?.accessoryType = (entries[indexPath.row].type == .dir) ? .disclosureIndicator : .none
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: FileListCell.reuseIdentifier, for: indexPath) as! FileListCell
            
        let entry = entries[indexPath.row]
        cell.configure(with: entry)
            
        return cell
    }
    
    ///
    /// Private: Function to add or replace a file or files in the array
    ///
    private func addFile(destination: URL) {
        self.entries.append(FileListEntry.getEntry(ofPath: destination.path))
        let newIndexPath = IndexPath(row: self.entries.count - 1, section: 0)
        self.tableView.insertRows(at: [newIndexPath], with: .automatic)
    }
    
    private func replaceFile(destination: URL) {
        let index = self.entries.firstIndex(where: { $0.name == destination.lastPathComponent} )
        if let index {
            self.entries.remove(at: index)
            let oldIndexPath = IndexPath(row: index, section: 0)
            self.tableView.deleteRows(at: [oldIndexPath], with: .automatic)
        }
        
        self.entries.append(FileListEntry.getEntry(ofPath: destination.path))
        let newIndexPath = IndexPath(row: self.entries.count - 1, section: 0)
        self.tableView.insertRows(at: [newIndexPath], with: .automatic)
    }
    
    private func replaceOrAddFile(destination: URL) {
        if FileManager.default.fileExists(atPath: destination.path) {
            replaceFile(destination: destination)
        } else {
            addFile(destination: destination)
        }
    }
}

func share(url: URL, remove: Bool = false) {
    let activityViewController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    
    if remove {
        activityViewController.completionWithItemsHandler = { _, _, _, _ in
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                print("Failed to remove file: \(error)")
            }
        }
    }
    
    activityViewController.modalPresentationStyle = .popover

    DispatchQueue.main.async {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let keyWindow = windowScene.windows.first(where: { $0.isKeyWindow }),
              let rootViewController = keyWindow.rootViewController else {
            print("No key window or root view controller found.")
            return
        }

        var topController = rootViewController
        while let presented = topController.presentedViewController {
            topController = presented
        }

        if let popoverController = activityViewController.popoverPresentationController {
            popoverController.sourceView = topController.view
            popoverController.sourceRect = CGRect(
                x: topController.view.bounds.midX,
                y: topController.view.bounds.midY,
                width: 0,
                height: 0
            )
            popoverController.permittedArrowDirections = []
        }

        topController.present(activityViewController, animated: true)
    }
}

extension FileListViewController {
    func presentQuickOpen() {
        guard let rootURL = project?.url else { return }
        let vc = ForkProjectLookupViewController(mode: .quickOpen, project: project, rootURL: rootURL) { [weak self] url, line in
            self?.openFileFromLookup(url: url, line: line)
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    func presentSearchInProject() {
        guard let rootURL = project?.url else { return }
        let vc = ForkProjectLookupViewController(mode: .textSearch, project: project, rootURL: rootURL) { [weak self] url, line in
            self?.openFileFromLookup(url: url, line: line)
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func openFileFromLookup(url: URL, line: Int?) {
        let targetLine: CFIndex? = line.map { CFIndex(max(0, $0 - 1)) }
        let targetCol: CFIndex? = line != nil ? 0 : nil
        guard let editorVC = CodeEditorViewController(project: project, url: url, line: targetLine, column: targetCol) else { return }
        let nav = UINavigationController(rootViewController: editorVC)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }
}

private final class ForkProjectLookupViewController: UITableViewController, UISearchResultsUpdating {
    enum Mode {
        case quickOpen
        case textSearch
    }

    struct Match {
        let url: URL
        let relativePath: String
        let line: Int?
        let preview: String?
    }

    private let mode: Mode
    private let project: NXProject?
    private let rootURL: URL
    private let onSelect: (URL, Int?) -> Void
    private var allFiles: [(url: URL, rel: String)] = []
    private var results: [Match] = []
    private let searchController = UISearchController(searchResultsController: nil)
    private let searchableExtensions: Set<String> = ["swift", "c", "cpp", "cc", "h", "hpp", "m", "mm", "plist", "json", "md", "txt"]

    init(mode: Mode, project: NXProject?, rootURL: URL, onSelect: @escaping (URL, Int?) -> Void) {
        self.mode = mode
        self.project = project
        self.rootURL = rootURL
        self.onSelect = onSelect
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = (mode == .quickOpen) ? "Open Quickly" : "Search in Project"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(closeSheet))
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = (mode == .quickOpen) ? "Filename..." : "Search text..."
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        loadProjectFiles()
        if mode == .quickOpen {
            results = allFiles.map { Match(url: $0.url, relativePath: $0.rel, line: nil, preview: nil) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.searchController.searchBar.becomeFirstResponder()
        }
    }

    @objc private func closeSheet() {
        dismiss(animated: true)
    }

    private func loadProjectFiles() {
        let fm = FileManager.default
        let basePath = rootURL.standardizedFileURL.path
        guard let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return }
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let full = url.standardizedFileURL.path
            let rel = full.hasPrefix(basePath + "/") ? String(full.dropFirst(basePath.count + 1)) : url.lastPathComponent
            if rel.hasPrefix(".cache") || rel.hasPrefix("Cache") { continue }
            if mode == .textSearch && !searchableExtensions.contains(url.pathExtension.lowercased()) { continue }
            allFiles.append((url: url, rel: rel))
        }
        allFiles.sort { $0.rel.localizedCaseInsensitiveCompare($1.rel) == .orderedAscending }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .quickOpen {
            if query.isEmpty {
                results = allFiles.map { Match(url: $0.url, relativePath: $0.rel, line: nil, preview: nil) }
            } else {
                results = allFiles
                    .filter { $0.rel.localizedCaseInsensitiveContains(query) }
                    .map { Match(url: $0.url, relativePath: $0.rel, line: nil, preview: nil) }
            }
            tableView.reloadData()
            return
        }

        guard !query.isEmpty else {
            results = []
            tableView.reloadData()
            return
        }

        let filesSnapshot = allFiles
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var found: [Match] = []
            for entry in filesSnapshot {
                guard let content = try? String(contentsOf: entry.url, encoding: .utf8) else { continue }
                let lines = content.components(separatedBy: .newlines)
                for (idx, lineText) in lines.enumerated() {
                    if lineText.localizedCaseInsensitiveContains(query) {
                        found.append(Match(
                            url: entry.url,
                            relativePath: entry.rel,
                            line: idx + 1,
                            preview: lineText.trimmingCharacters(in: .whitespaces)
                        ))
                        if found.count >= 250 { break }
                    }
                }
                if found.count >= 250 { break }
            }
            DispatchQueue.main.async {
                guard let self,
                      (self.searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
                self.results = found
                self.tableView.reloadData()
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return results.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LookupCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "LookupCell")
        let match = results[indexPath.row]
        if let line = match.line {
            cell.textLabel?.text = "\(match.relativePath):\(line)"
            cell.detailTextLabel?.text = match.preview
            cell.detailTextLabel?.textColor = .secondaryLabel
        } else {
            cell.textLabel?.text = match.url.lastPathComponent
            cell.detailTextLabel?.text = match.relativePath
            cell.detailTextLabel?.textColor = .secondaryLabel
        }
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let match = results[indexPath.row]
        dismiss(animated: true) {
            self.onSelect(match.url, match.line)
        }
    }
}
