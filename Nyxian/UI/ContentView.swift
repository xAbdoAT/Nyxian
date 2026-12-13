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

import Foundation
import SwiftUI
import UIKit

@objc class ContentViewController: NXUITableViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var sessionIndex: IndexPath? = nil
    var projectsList: [String:[NXProject]] = [:]
    private var iconPickerProject: NXProject? = nil
    private var iconPickerIndexPath: IndexPath? = nil
    
    @objc init() {
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func reloadProjectsFromDisk() {
        let rawProjectsList = NXProject.listProjects(at: NXBootstrap.shared().rootURL.appendingPathComponent("Projects")) as! [String: [NXProject]]
        var buckets: [String: [NXProject]] = [:]
        
        for project in rawProjectsList.values.flatMap({ $0 }) {
            let key = Self.sectionKey(for: project)
            buckets[key, default: []].append(project)
        }
        
        self.projectsList = buckets
        self.tableView.reloadData()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.tableView.register(ProjectTableCell.self, forCellReuseIdentifier: ProjectTableCell.reuseIdentifier)
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        self.title = "Projects"

        let createItem = UIBarButtonItem(
            barButtonSystemItem: .add,
            target: self,
            action: #selector(presentProjectCreationSheet)
        )
        let importItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.down.fill"),
            style: .plain,
            target: self,
            action: #selector(presentImportPicker)
        )
        self.navigationItem.setRightBarButtonItems([createItem, importItem], animated: false)
        
        ForkSDKPatches.apply()
        NXMCPServer.shared.startIfEnabled()
        reloadProjectsFromDisk()
    }

    @objc private func presentProjectCreationSheet() {
        let model = ProjectTemplateOptionsModel(schemeKind: .app)
        let view = ProjectCreationSheetView(
            model: model,
            onCancel: { [weak self] in
                self?.dismiss(animated: true)
            },
            onCreate: { [weak self] in
                guard let self = self else { return }
                if self.createProject(from: model) {
                    self.dismiss(animated: true)
                }
            }
        )
        
        _ = view.presentationBackground(Color(uiColor: LDETheme.currentTheme!.backgroundColor))

        let hostingController = UIHostingController(rootView: view)
        hostingController.modalPresentationStyle = .pageSheet
        if let sheet = hostingController.sheetPresentationController {
            sheet.detents = [
                .custom(identifier: .init("templateFit")) { context in
                    min(560, context.maximumDetentValue)
                },
                .large()
            ]
            sheet.prefersGrabberVisible = true
        }
        hostingController.view.backgroundColor = LDETheme.currentTheme!.backgroundColor;
        present(hostingController, animated: true)
    }

    @objc private func presentImportPicker() {
        let documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip], asCopy: true)
        documentPicker.delegate = self
        documentPicker.modalPresentationStyle = .formSheet
        self.present(documentPicker, animated: true)
    }
    
    func addProject(_ project: NXProject) {
        let key = {
            switch project.projectConfig.schemeKind {
            case .app: return "applications"
            case .utility: return "utilities"
            case .kSurfaceKext: return "kernel extension"
            default: return "unknown"
            }
        }()
        
        let oldSections = projectsList.keys.sorted { sortKeys($0, $1) }
        let oldSectionForKey = oldSections.firstIndex(of: key)
        
        if var list = self.projectsList[key] {
            list.append(project)
            self.projectsList[key] = list
        } else {
            self.projectsList[key] = [project]
        }
        
        let newSections = updateSections()
        _ = newSections
        self.tableView.reloadData()
    }

    func removeProject(_ project: NXProject) {
        project.remove()
        let key = {
            switch project.projectConfig.schemeKind {
            case .app: return "applications"
            case .utility: return "utilities"
            case .kSurfaceKext: return "kernel extension"
            default: return "unknown"
            }
        }()
        
        guard var list = self.projectsList[key] else { return }
        
        let oldSections = projectsList.keys.sorted { sortKeys($0, $1) }
        let oldSectionForKey = oldSections.firstIndex(of: key)
        let oldRow = list.firstIndex { $0.url == project.url }
        
        list.removeAll { $0.url == project.url }
        
        if list.isEmpty {
            self.projectsList.removeValue(forKey: key)
        } else {
            self.projectsList[key] = list
        }
        
        let newSections = updateSections()
        _ = newSections
        _ = oldSections
        _ = oldSectionForKey
        _ = oldRow
        self.tableView.reloadData()
    }

    private func updateSections() -> [String] {
        return projectsList
            .filter { !$0.value.isEmpty }
            .sorted { sortKeys($0.key, $1.key) }
            .map { $0.key }
    }
    
    private func sortKeys(_ a: String, _ b: String) -> Bool {
        let keyA = a.lowercased()
        let keyB = b.lowercased()
        if keyA == "applications" { return true }
        if keyB == "applications" { return false }
        if keyA == "utilities" { return true }
        if keyB == "utilities" { return false }
        if keyA == "unknown" { return false }
        if keyB == "unknown" { return true }
        return keyA < keyB
    }
    
    private func createProject(from optionsModel: ProjectTemplateOptionsModel) -> Bool {
        let name = optionsModel.productName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Product name is required", withDelay: 0.0)
            return false
        }
        
        optionsModel.saveOrganizationIdentifier()
        
        guard let project = NXProject.createProject(
            at: NXBootstrap.shared().rootURL.appendingPathComponent("Projects"),
            withName: name,
            withOrganizationIdentifier: optionsModel.normalizedOrganizationIdentifier,
            withBundleIdentifier: optionsModel.bundleIdentifier,
            withSchemeKind: optionsModel.schemeKind,
            withLanguageKind: optionsModel.selectedLanguage,
            withInterfaceKind: optionsModel.selectedInterface) else
        {
            NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Failed to create project", withDelay: 0.0)
            return false
        }
        
        addProject(project)
        return true
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if sessionIndex != nil {
            reloadProjectsFromDisk()
        }
    }
    
    private var sortedSectionKeys: [String] {
        projectsList.keys.sorted(by: sortKeys)
    }
    
    private static func sectionKey(for project: NXProject) -> String {
        switch project.projectConfig.schemeKind {
        case .app: return "applications"
        case .utility: return "utilities"
        case .kSurfaceKext: return "kernel extension"
        default: return "unknown"
        }
    }
    
    private func sectionTitle(for key: String) -> String {
        switch key {
        case "applications": return "Applications"
        case "utilities": return "Utilities"
        case "kernel extension": return "Kernel Extensions"
        default: return key.capitalized
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        let key = sortedSectionKeys[section]
        let sectionProjects = self.projectsList[key] ?? []
        return "\(sectionTitle(for: key)) (\(sectionProjects.count))"
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let key = sortedSectionKeys[section]
        let sectionProjects = self.projectsList[key] ?? []
        return sectionProjects.count
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.projectsList.count
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let key = sortedSectionKeys[indexPath.section]
        let sectionProjects = self.projectsList[key] ?? []
        let project: NXProject = sectionProjects[indexPath.row]
        let cell: ProjectTableCell = self.tableView.dequeueReusableCell(withIdentifier: ProjectTableCell.reuseIdentifier) as! ProjectTableCell
        let icon: UIImage? = {
            switch project.projectConfig.schemeKind {
            case .app: return projectIcon(for: project)
            case .kSurfaceKext: return UIImage(systemName: "puzzlepiece.extension.fill")
            default: return UIImage(named: "UtilityIcon")
            }
        }()
        cell.configure(displayName: project.projectConfig.displayName, bundleIdentifier: project.projectConfig.bundleid, appIcon: icon, showArrow: UIDevice.current.userInterfaceIdiom != .pad, cacheKey: project.url.path)
        return cell
    }

    private func projectIcon(for project: NXProject) -> UIImage? {
        guard let resourcesURL = project.resourcesURL else { return nil }
        var candidates: [String] = []
        if let info = project.projectConfig.infoDictionary as? [String: Any],
           let icons = info["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            for base in files {
                candidates.append(contentsOf: ["\(base)@3x.png", "\(base)@2x.png", "\(base).png", base])
            }
        }
        candidates.append(contentsOf: ["AppIcon60x60@3x.png", "AppIcon60x60@2x.png", "AppIcon60x60.png", "AppIcon.png"])
        for name in candidates {
            let iconURL = resourcesURL.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: iconURL.path),
               let img = UIImage(contentsOfFile: iconURL.path) {
                return img
            }
        }
        return nil
    }

    private func canPickIcon(for project: NXProject) -> Bool {
        return project.projectConfig.schemeKind == .app
    }

    private func presentIconPicker(for project: NXProject, at indexPath: IndexPath) {
        guard canPickIcon(for: project) else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Photo Library is not available", withDelay: 0.0)
            return
        }

        iconPickerProject = project
        iconPickerIndexPath = indexPath

        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.image"]
        picker.allowsEditing = true
        picker.delegate = self
        present(picker, animated: true)
    }

    private func squareImage(from image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let side = min(width, height)
        let rect = CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
        guard let cropped = cgImage.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private func resizedPNGData(from image: UIImage, size: CGSize) -> Data? {
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.pngData()
    }

    private func saveIcon(_ image: UIImage, for project: NXProject) throws {
        guard let resourcesURL = project.resourcesURL else {
            throw NSError(domain: "com.emexlab.nyxian.projectIcon", code: 5, userInfo: [NSLocalizedDescriptionKey: "Resources folder is not available"])
        }

        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        guard let square = squareImage(from: image) else {
            throw NSError(domain: "com.emexlab.nyxian.projectIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid image"])
        }

        let files: [(String, CGSize)] = [
            ("AppIcon60x60.png", CGSize(width: 60, height: 60)),
            ("AppIcon60x60@2x.png", CGSize(width: 120, height: 120)),
            ("AppIcon60x60@3x.png", CGSize(width: 180, height: 180))
        ]

        for (fileName, size) in files {
            guard let data = resizedPNGData(from: square, size: size) else {
                throw NSError(domain: "com.emexlab.nyxian.projectIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to resize image"])
            }
            try data.write(to: resourcesURL.appendingPathComponent(fileName), options: .atomic)
        }

        let plistURL = project.url.appendingPathComponent("Config/Project.plist")
        let plistData = try Data(contentsOf: plistURL)
        guard var plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw NSError(domain: "com.emexlab.nyxian.projectIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Invalid Project.plist"])
        }

        let iconInfo: [String: Any] = [
            "CFBundlePrimaryIcon": [
                "CFBundleIconFiles": ["AppIcon60x60"],
                "CFBundleIconName": "AppIcon"
            ]
        ]

        if var bundleInfo = plist["NXBundleInfo"] as? [String: Any] {
            bundleInfo["CFBundleIcons"] = iconInfo
            plist["NXBundleInfo"] = bundleInfo
        } else {
            plist["NXBundleInfo"] = [
                "CFBundleIcons": iconInfo
            ]
        }

        let outputData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try outputData.write(to: plistURL, options: .atomic)
        _ = project.reload()
        ProjectTableCell.iconCache.removeAllObjects()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        iconPickerProject = nil
        iconPickerIndexPath = nil
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
        picker.dismiss(animated: true)

        guard let project = iconPickerProject,
              let selectedImage = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) else {
            iconPickerProject = nil
            iconPickerIndexPath = nil
            return
        }

        let indexPath = iconPickerIndexPath
        iconPickerProject = nil
        iconPickerIndexPath = nil

        do {
            try saveIcon(selectedImage, for: project)
            if let indexPath = indexPath {
                tableView.reloadRows(at: [indexPath], with: .automatic)
            } else {
                tableView.reloadData()
            }
            NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Project icon updated", withDelay: 0.0)
        } catch {
            NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: error.localizedDescription, withDelay: 0.0)
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        
        sessionIndex = indexPath
        
        let key = sortedSectionKeys[indexPath.section]
        let sectionProjects = self.projectsList[key] ?? []
        
        let selectedProject: NXProject = sectionProjects[indexPath.row]
        
        if UIDevice.current.userInterfaceIdiom == .pad {
            let padFileVC: MainSplitViewController = MainSplitViewController(project: selectedProject)
            padFileVC.modalPresentationStyle = .fullScreen
            self.present(padFileVC, animated: true)
        } else {
            let fileVC = FileListViewController(project: selectedProject)
            self.navigationController?.pushViewController(fileVC, animated: true)
        }
    }
    
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { suggestedActions in
            let key = self.sortedSectionKeys[indexPath.section]
            let sectionProjects = self.projectsList[key] ?? []
            let project: NXProject = sectionProjects[indexPath.row]

            var actions: [UIAction] = []
            if self.canPickIcon(for: project) {
                let changeIcon = UIAction(title: "Change Icon", image: UIImage(systemName: "photo.fill")) { _ in
                    self.presentIconPicker(for: project, at: indexPath)
                }
                actions.append(changeIcon)
            }

            let rename = UIAction(title: "Rename…", image: UIImage(systemName: "pencil")) { _ in
                self.promptRenameProject(project)
            }
            actions.append(rename)

            if project.projectConfig.schemeKind == .app {
                let exportIPA = UIAction(title: "Export .ipa", image: UIImage(systemName: "shippingbox.fill")) { _ in
                    buildProjectWithArgumentUI(targetViewController: self, project: project, buildType: .export)
                }
                actions.append(exportIPA)
            }

            let export: UIAction = UIAction(title: "Export Zip", image: UIImage(systemName: "square.and.arrow.up.fill")) { _ in
                DispatchQueue.global(qos: .userInitiated).async {
                    let displayName = project.projectConfig.displayName ?? "Project"
                    let zipPath: String = "\(NSTemporaryDirectory())/\(displayName).zip"
                    let fm = FileManager.default
                    let stageRoot = URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("nyxian-export-\(UUID().uuidString)")
                    let stageProject = stageRoot.appendingPathComponent(displayName)
                    let excludedDirs: Set<String> = [".git", ".hg", ".svn", "__pycache__", ".cache", "build", "payload", "backups"]
                    let excludedExts: Set<String> = ["o", "tmp", "ipa", "pyc", "pyo"]
                    let excludedFiles: Set<String> = [".ds_store", "thumbs.db", "desktop.ini"]

                    defer { try? fm.removeItem(at: stageRoot) }

                    var exportSourcePath = project.url.path
                    if (try? fm.createDirectory(at: stageProject, withIntermediateDirectories: true)) != nil,
                       let enumerator = fm.enumerator(at: project.url, includingPropertiesForKeys: [.isDirectoryKey]) {
                        let basePath = project.url.standardizedFileURL.path
                        while let itemURL = enumerator.nextObject() as? URL {
                            let nameLower = itemURL.lastPathComponent.lowercased()
                            let isDir = (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                            if isDir {
                                if excludedDirs.contains(nameLower) {
                                    enumerator.skipDescendants()
                                    continue
                                }
                            } else {
                                if excludedFiles.contains(nameLower) || excludedExts.contains(itemURL.pathExtension.lowercased()) {
                                    continue
                                }
                            }
                            let itemPath = itemURL.standardizedFileURL.path
                            guard itemPath.hasPrefix(basePath) else { continue }
                            let relPath = String(itemPath.dropFirst(basePath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            guard !relPath.isEmpty else { continue }
                            let destURL = stageProject.appendingPathComponent(relPath)
                            if isDir {
                                try? fm.createDirectory(at: destURL, withIntermediateDirectories: true)
                            } else {
                                try? fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                                try? fm.removeItem(at: destURL)
                                try? fm.copyItem(at: itemURL, to: destURL)
                            }
                        }
                        exportSourcePath = stageProject.path
                    }

                    zipDirectoryAtPath(exportSourcePath, zipPath, true)
                    share(url: URL(fileURLWithPath: zipPath), remove: true)
                }
            }
            actions.append(export)
            
            let item: UIAction = UIAction(title: "Remove", image: UIImage(systemName: "trash.fill"), attributes: .destructive) { _ in
                self.presentConfirmationAlert(
                    title: "Warning",
                    message: "Are you sure you want to remove \"\(project.projectConfig.displayName!)\"?",
                    confirmTitle: "Remove",
                    confirmStyle: .destructive)
                {
                    self.removeProject(project)
                }
            }
            actions.append(item)
            
            return UIMenu(children: actions)
        }
    }

    private func promptRenameProject(_ project: NXProject) {
        let oldName = project.projectConfig.displayName ?? ""
        let alert = UIAlertController(title: "Rename Project", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = oldName
            field.clearButtonMode = .whileEditing
            field.autocapitalizationType = .words
            field.returnKeyType = .done
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self, weak alert] _ in
            let newName = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let self, !newName.isEmpty, newName != oldName else { return }
            let plistURL = project.url.appendingPathComponent("Config/Project.plist")
            guard let data = try? Data(contentsOf: plistURL),
                  var plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: "Could not read Config/Project.plist", withDelay: 0.0)
                return
            }
            plist["NXDisplayName"] = newName
            if plist["LDEDisplayName"] != nil {
                plist["LDEDisplayName"] = newName
            }
            if var bundleInfo = plist["NXBundleInfo"] as? [String: Any] {
                bundleInfo["CFBundleDisplayName"] = newName
                bundleInfo["CFBundleName"] = newName
                plist["NXBundleInfo"] = bundleInfo
            }
            if let outData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? outData.write(to: plistURL, options: .atomic)
                project.projectConfig.reloadData()
                self.reloadProjectsFromDisk()
            }
        })
        present(alert, animated: true)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        do {
            guard let selectedURL = urls.first else { return }
            let fm = FileManager.default
            let extractFirst = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Proj_\(UUID().uuidString)")
            try fm.createDirectory(at: extractFirst, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: extractFirst) }

            if selectedURL.pathExtension.lowercased() == "swiftpm" {
                let dst = extractFirst.appendingPathComponent(selectedURL.lastPathComponent)
                try fm.copyItem(at: selectedURL, to: dst)
            } else {
                guard unzipArchiveAtPath(selectedURL.path, extractFirst.path) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }

            // Unpack any nested .zip files at top level if no project was found yet
            if let topItems = try? fm.contentsOfDirectory(at: extractFirst, includingPropertiesForKeys: nil) {
                for item in topItems where item.pathExtension.lowercased() == "zip" {
                    let sub = extractFirst.appendingPathComponent(item.deletingPathExtension().lastPathComponent)
                    try? fm.createDirectory(at: sub, withIntermediateDirectories: true)
                    _ = unzipArchiveAtPath(item.path, sub.path)
                    try? fm.removeItem(at: item)
                }
            }

            var nyxianDirs: [URL] = []
            var swiftpmDirs: [URL] = []
            if let enumerator = fm.enumerator(at: extractFirst, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                    let name = url.lastPathComponent
                    if name == "__MACOSX" || name == ".git" { enumerator.skipDescendants(); continue }
                    if fm.fileExists(atPath: url.appendingPathComponent("Config/Project.plist").path) {
                        nyxianDirs.append(url)
                        enumerator.skipDescendants()
                    } else if name.hasSuffix(".swiftpm") || fm.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
                        swiftpmDirs.append(url)
                        enumerator.skipDescendants()
                    }
                }
            }

            var importedCount = 0
            let projectsRoot = NXBootstrap.shared().rootURL.appendingPathComponent("Projects")

            for dir in nyxianDirs {
                let dest = projectsRoot.appendingPathComponent(UUID().uuidString)
                try fm.moveItem(at: dir, to: dest)
                if let project = NXProject(url: dest) {
                    addProject(project)
                    importedCount += 1
                }
            }

            if nyxianDirs.isEmpty {
                for spmDir in swiftpmDirs {
                    if let project = importSwiftPMDirectory(spmDir, selectedName: selectedURL.deletingPathExtension().lastPathComponent) {
                        addProject(project)
                        importedCount += 1
                    }
                }
            }

            if importedCount == 0 {
                let items = try fm.contentsOfDirectory(atPath: extractFirst.path).filter { !$0.hasPrefix("__") && !$0.hasPrefix(".") }
                guard !items.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
                let dest = projectsRoot.appendingPathComponent(UUID().uuidString)
                if items.contains("Config") {
                    try fm.moveItem(at: extractFirst, to: dest)
                } else {
                    try fm.moveItem(at: extractFirst.appendingPathComponent(items[0]), to: dest)
                }
                if let project = NXProject(url: dest) {
                    addProject(project)
                    importedCount += 1
                }
            }

            if importedCount > 0 {
                NXAlertDiagnosticPresenter.notifyUser(with: .note, withMessage: "Imported \(importedCount) project\(importedCount == 1 ? "" : "s")", withDelay: 0.0)
            }
        } catch {
            NXAlertDiagnosticPresenter.notifyUser(with: .error, withMessage: error.localizedDescription, withDelay: 0.0)
        }
    }

    private func importSwiftPMDirectory(_ dir: URL, selectedName: String) -> NXProject? {
        let fm = FileManager.default
        let rawName = dir.deletingPathExtension().lastPathComponent
        let appName = (rawName.isEmpty || rawName.hasPrefix("Proj_")) ? selectedName : rawName
        let clean = appName.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        let org = UserDefaults.standard.string(forKey: "LDEOrganizationPrefix") ?? "com.example"
        let bundleID = "\(org).\(clean.isEmpty ? "App" : clean)"
        let projectsRoot = NXBootstrap.shared().rootURL.appendingPathComponent("Projects")

        guard let project = NXProject.createProject(
            at: projectsRoot,
            withName: appName,
            withOrganizationIdentifier: org,
            withBundleIdentifier: bundleID,
            withSchemeKind: .app,
            withLanguageKind: .swift,
            withInterfaceKind: .swiftUI
        ) else { return nil }

        // Remove default template Swift files so the Playgrounds @main doesn't collide
        if let existing = try? fm.contentsOfDirectory(at: project.url, includingPropertiesForKeys: nil) {
            for item in existing where item.pathExtension == "swift" {
                try? fm.removeItem(at: item)
            }
        }

        if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let ext = fileURL.pathExtension.lowercased()
                if ext == "swift" {
                    let dst = project.url.appendingPathComponent(fileURL.lastPathComponent)
                    try? fm.copyItem(at: fileURL, to: dst)
                } else if ["png", "jpg", "jpeg"].contains(ext), let resURL = project.resourcesURL {
                    try? fm.createDirectory(at: resURL, withIntermediateDirectories: true)
                    let dst = resURL.appendingPathComponent(fileURL.lastPathComponent)
                    if !fm.fileExists(atPath: dst.path) {
                        try? fm.copyItem(at: fileURL, to: dst)
                    }
                }
            }
        }
        return project
    }
    
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if #available(iOS 26.0, *) {
            return 80
        } else {
            return 70
        }
    }
}

final class ProjectTemplateOptionsModel: ObservableObject {
    private static let organizationIdentifierDefaultsKey = "LDEOrganizationPrefix"
    private static let defaultOrganizationIdentifier = "com.example"
    private static let allowedIdentifierCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")

    @Published var step: ProjectCreationStep = .template
    @Published private(set) var schemeKind: NXProjectSchemeKind
    private let appLanguages: [ProjectTemplatePickerOption] = [
        ProjectTemplatePickerOption(id: "Swift", title: "Swift"),
        ProjectTemplatePickerOption(id: "ObjC", title: "Objective-C")
    ]
    private let utilityLanguages: [ProjectTemplatePickerOption] = [
        ProjectTemplatePickerOption(id: "Swift", title: "Swift"),
        ProjectTemplatePickerOption(id: "ObjC", title: "Objective-C"),
        ProjectTemplatePickerOption(id: "C++", title: "C++"),
        ProjectTemplatePickerOption(id: "C", title: "C")
    ]
    private let kextLanguages: [ProjectTemplatePickerOption] = [
        ProjectTemplatePickerOption(id: "C", title: "C")
    ]
    private let interfaces: [ProjectTemplatePickerOption] = [
        ProjectTemplatePickerOption(id: "SwiftUI", title: "SwiftUI"),
        ProjectTemplatePickerOption(id: "UIKit", title: "UIKit")
    ]

    @Published var productName = ""
    @Published var organizationIdentifier: String
    @Published private var selectedLanguageID = "Swift"
    @Published private var selectedInterfaceID = "SwiftUI"

    init(schemeKind: NXProjectSchemeKind) {
        self.schemeKind = schemeKind
        self.organizationIdentifier = UserDefaults.standard.string(forKey: Self.organizationIdentifierDefaultsKey) ?? Self.defaultOrganizationIdentifier
    }

    var showsAppOptions: Bool {
        return schemeKind == .app
    }
    
    var showLanguageOptions: Bool {
        return schemeKind != .kSurfaceKext
    }

    var normalizedOrganizationIdentifier: String {
        return Self.organizationIdentifier(from: organizationIdentifier)
    }

    var bundleIdentifier: String {
        let productIdentifier = Self.productIdentifier(from: productName)
        return [normalizedOrganizationIdentifier, productIdentifier]
            .filter { !$0.isEmpty }
            .joined(separator: ".")
    }

    var selectedLanguage: NXProjectLanguageKind {
        switch selectedLanguageID {
        case "ObjC": return .objectiveC
        case "C++": return .CXX
        case "C": return .C
        default: return .swift
        }
    }

    var selectedInterface: NXProjectInterfaceKind {
        guard schemeKind == .app else { return .unknown }
        return selectedInterfaceID == "SwiftUI" ? .swiftUI : .uiKit
    }

    var languageSelection: String {
        get { selectedLanguageID }
        set { selectLanguage(id: newValue) }
    }

    var interfaceSelection: String {
        get { selectedInterfaceID }
        set { selectInterface(id: newValue) }
    }

    var languageOptions: [ProjectTemplatePickerOption] {
        if schemeKind == .utility {
            return utilityLanguages
        } else if schemeKind == .kSurfaceKext {
            return kextLanguages
        }
        return appLanguages
    }
    
    var interfaceDisabledIDs: Set<String> {
        selectedLanguageID == "ObjC" ? ["SwiftUI"] : []
    }

    var interfaceOptions: [ProjectTemplatePickerOption] {
        return interfaces
    }

    func selectProjectType(_ schemeKind: NXProjectSchemeKind) {
        self.schemeKind = schemeKind
        if schemeKind == .app {
            switch selectedLanguageID {
            case "Swift", "ObjC":
                break
            default:
                selectedLanguageID = "Swift"
            }
        }

        if selectedInterfaceID == "SwiftUI" {
            selectedLanguageID = "Swift"
        }
    }

    func saveOrganizationIdentifier() {
        let value = normalizedOrganizationIdentifier
        guard !value.isEmpty else { return }
        organizationIdentifier = value
        UserDefaults.standard.set(value, forKey: Self.organizationIdentifierDefaultsKey)
    }

    private func selectLanguage(id: String) {
        selectedLanguageID = id
        if selectedLanguageID == "ObjC" {
            selectedInterfaceID = "UIKit"
        }
    }

    private func selectInterface(id: String) {
        selectedInterfaceID = id
        if selectedInterfaceID == "SwiftUI" {
            selectedLanguageID = "Swift"
        }
    }

    private static func organizationIdentifier(from value: String) -> String {
        return value
            .split(separator: ".", omittingEmptySubsequences: true)
            .map { productIdentifier(from: String($0).lowercased()) }
            .filter { !$0.isEmpty }
            .joined(separator: ".")
    }

    private static func productIdentifier(from value: String) -> String {
        let source = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var output = ""
        var lastWasReplacement = false

        for scalar in source.unicodeScalars {
            if allowedIdentifierCharacters.contains(scalar) {
                output.unicodeScalars.append(scalar)
                lastWasReplacement = false
            } else if !lastWasReplacement {
                output.append("-")
                lastWasReplacement = true
            }
        }

        return output.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}

struct ProjectTemplateOptionsView: View {
    @ObservedObject var model: ProjectTemplateOptionsModel
    
    private var textColor: Color { Color(uiColor: LDETheme.currentTheme!.textColor) }
    private var hairlineColor: Color { Color(uiColor: LDETheme.currentTheme!.gutterHairlineColor) }
    private var groupBackground: Color { textColor.opacity(0.05) }
    private var secondaryTextColor: Color { textColor.opacity(0.6) }
    
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                templateTextField(
                    label: "Product Name",
                    placeholder: "Product Name",
                    text: $model.productName
                )
                themedDivider
                templateTextField(
                    label: "Organization Identifier",
                    placeholder: "com.example",
                    text: $model.organizationIdentifier,
                    keyboardType: .URL
                )
                themedDivider
                generatedIdentifierRow
            }
            .background(groupBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            
            VStack(spacing: 8) {
                if model.showsAppOptions {
                    ProjectTemplatePickerRow(
                        title: "Interface:",
                        options: model.interfaceOptions,
                        disabledIDs: model.interfaceDisabledIDs,
                        selectionID: $model.interfaceSelection
                    )
                }
                
                if model.showLanguageOptions {
                    ProjectTemplatePickerRow(
                        title: "Language:",
                        options: model.languageOptions,
                        selectionID: $model.languageSelection
                    )
                }
            }
        }
        .padding(.top, 2)
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if model.schemeKind == .kSurfaceKext {
                model.languageSelection = "C"
            }
        }
    }
    
    private var themedDivider: some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(height: 1 / UIScreen.main.scale)
            .padding(.leading, 12)
    }
    
    private var generatedIdentifierRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Bundle Identifier")
                .font(.caption)
                .foregroundStyle(secondaryTextColor)
            Text(model.bundleIdentifier.isEmpty ? " " : model.bundleIdentifier)
                .font(.callout)
                .foregroundStyle(secondaryTextColor)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private func templateTextField(label: String,
                                   placeholder: String,
                                   text: Binding<String>,
                                   keyboardType: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(secondaryTextColor)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.callout)
                .foregroundStyle(textColor)
                .tint(textColor)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(keyboardType)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// One-time edits of Nyxian's own copy of the iOS SDK so @State works without Xcode-only SwiftUIMacros.
enum ForkSDKPatches {
    private static let markerName = ".nyxian-fork-sdk-patches"
    private static let version = "1"
    private static let xcodeOnlyMacros = ["State"]

    static func apply(force: Bool = false) {
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            let sdk: URL = NXBootstrap.shared().sdkURL
            let marker = sdk.appendingPathComponent(markerName)
            guard fm.fileExists(atPath: sdk.path) else { return }
            if !force, (try? String(contentsOf: marker, encoding: .utf8)) == version { return }

            var patchedFiles = 0
            for framework in ["SwiftUICore", "SwiftUI"] {
                let modules = sdk.appendingPathComponent("System/Library/Frameworks/\(framework).framework/Modules")
                guard let enumerator = fm.enumerator(at: modules, includingPropertiesForKeys: nil) else { continue }
                for case let url as URL in enumerator where url.pathExtension == "swiftinterface" {
                    guard var text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    let original = text
                    for name in xcodeOnlyMacros {
                        text = text.replacingOccurrences(
                            of: #"\bmacro\s+"# + name + #"(?=\s*[(<])"#,
                            with: "macro __NyxianXcodeOnly" + name,
                            options: .regularExpression
                        )
                    }
                    if text != original, (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                        patchedFiles += 1
                    }
                }
            }
            if patchedFiles > 0 {
                let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                if let items = try? fm.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil) {
                    for item in items where item.lastPathComponent.hasPrefix("SwiftUI") && item.pathExtension == "swiftmodule" {
                        try? fm.removeItem(at: item)
                    }
                }
            }
            try? version.write(to: marker, atomically: true, encoding: .utf8)
        }
    }
}
