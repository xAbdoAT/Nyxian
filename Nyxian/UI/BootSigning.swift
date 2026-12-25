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

struct BootSigningIdentity {
    let certificate: Data
    let password: String
    let profile: Data
    let context: Data
}

func currentBootSigningIdentity() throws -> BootSigningIdentity {
    guard let certificate = NXBootSigningCertificateData(),
          let profile = NXBootSigningProfileData() else {
        throw NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Import the certificate matching Nyxian's embedded provisioning profile before continuing."])
    }
    
    let password = NXBootSigningCertificatePassword() ?? ""
    var error: NSError?
    guard let context = NXBootValidateSigningIdentity(certificate, password, profile, Bundle.main.bundleIdentifier ?? "", Date(), &error) else {
        throw error ?? NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Signing certificate validation failed."])
    }
    
    return BootSigningIdentity(certificate: certificate, password: password, profile: profile, context: context)
}

func validateBootSigningSnapshot(_ identity: BootSigningIdentity) throws {
    var error: NSError?
    guard let context = NXBootValidateSigningIdentity(identity.certificate, identity.password, identity.profile, Bundle.main.bundleIdentifier ?? "", Date(), &error), context == identity.context else {
        throw error ?? NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "The signing identity is no longer valid."])
    }
}

func requireBootSigning(showSetup: @escaping (BootSigningImportController) -> Void, completion: @escaping () -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        let containerPath = (Bundle.main.bundlePath as NSString).deletingLastPathComponent
        let markerPath = (containerPath as NSString).appendingPathComponent("_TrollStore")
        let bundledHelper = (Bundle.main.bundlePath as NSString).appendingPathComponent("trollstorehelper")
        let tsAvailable = FileManager.default.fileExists(atPath: markerPath) &&
            (FileManager.default.fileExists(atPath: bundledHelper) || FileManager.default.fileExists(atPath: "/Applications/TrollStore.app/trollstorehelper"))
        let tsEnabled = tsAvailable && (UserDefaults.standard.object(forKey: "LDEUseTrollStoreInstall") as? Bool ?? true)
        if tsEnabled {
            DispatchQueue.main.async {
                completion()
            }
            return
        }
        importNyxLoaderCertificate()
        do {
            _ = try currentBootSigningIdentity()
            DispatchQueue.main.async {
                completion()
            }
        } catch {
            DispatchQueue.main.async {
                let importer = BootSigningImportController(completion: completion)
                showSetup(importer)
            }
        }
    }
}

final class BootSigningImportController: NSObject, UIDocumentPickerDelegate {
    let recoveryController: NXRecoveryViewController
    private let imported: () -> Void
    private let onCancel: (() -> Void)?
    private var selected: Data?
    private var selectedName = "Choose Certificate (.p12)"
    private var selectedProfile: Data? = NXBootSigningProfileData()
    private var selectedProfileName = (NXBootSigningProfileData() != nil) ? "Using Embedded Profile" : "Choose Profile (.mobileprovision)"
    private var pickingProfile = false
    private var password = ""
    private var message = ""
    private var working = false
    private var canvas: NXRecoverySurface {
        recoveryController.view as! NXRecoverySurface
    }
    
    init(recoveryController: NXRecoveryViewController = NXRecoveryViewController(), onCancel: (() -> Void)? = nil, completion: @escaping () -> Void) {
        self.recoveryController = recoveryController
        self.onCancel = onCancel
        self.imported = completion
        super.init()
        canvas.onPasswordChanged = { [weak self] value in
            self?.password = value
        }
        updateControls()
    }
    
    private func showMessage(_ text: String, isError: Bool = false) {
        message = text
        updateControls()
        if isError {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
    
    private func updateControls() {
        let choose: NXRecoveryItem = NXRecoveryItem(title: selectedName) { [weak self] _ in self?.pick(profile: false) }
        let chooseProfile: NXRecoveryItem = NXRecoveryItem(title: selectedProfileName) { [weak self] _ in self?.pick(profile: true) }
        let input: NXRecoveryItem = NXRecoveryItem(title: "Certificate password") { [weak self] _ in
            guard let self, !self.working else { return }
            self.canvas.focusCertificatePassword()
        }
        let submit: NXRecoveryItem = NXRecoveryItem(title: working ? "Validating certificate…" : "Validate and Continue") { [weak self] _ in self?.save() }
        choose.enabled = !working
        chooseProfile.enabled = !working
        input.enabled = !working
        submit.enabled = !working && selected != nil && (selectedProfile ?? NXBootSigningProfileData()) != nil
        var items: [NXRecoveryItem] = [choose, chooseProfile, input, submit]
        if let onCancel = self.onCancel {
            let back: NXRecoveryItem = NXRecoveryItem(title: "Back") { [weak self] _ in
                self?.recoveryController.view.endEditing(true)
                onCancel()
            }
            back.enabled = !working
            items.append(back)
        } else {
            let containerPath = (Bundle.main.bundlePath as NSString).deletingLastPathComponent
            let markerPath = (containerPath as NSString).appendingPathComponent("_TrollStore")
            if FileManager.default.fileExists(atPath: markerPath) {
                let skip: NXRecoveryItem = NXRecoveryItem(title: "Skip (Use TrollStore)") { [weak self] _ in
                    self?.recoveryController.view.endEditing(true)
                    UserDefaults.standard.set(true, forKey: "LDEUseTrollStoreInstall")
                    self?.imported()
                }
                skip.enabled = !working
                items.append(skip)
            }
        }
        recoveryController.enterRecovery(withHeader: "Signing Certificate", instructions: message, footer: nil, items: items, onSelect: nil, onMove: nil)
        canvas.showCertificatePassword(password)
    }
    
    private func pick(profile: Bool) {
        guard !working else {
            return
        }
        pickingProfile = profile
        recoveryController.view.endEditing(true)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .item], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        recoveryController.present(picker, animated: true)
    }
    
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 && size <= 16 * 1024 * 1024 else {
                throw NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a file smaller than 16 MB."])
            }
            let data = try Data(contentsOf: url)
            guard !data.isEmpty, data.count <= 16 * 1024 * 1024 else {
                throw NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose a file smaller than 16 MB."])
            }
            if pickingProfile {
                selectedProfile = data
                selectedProfileName = url.lastPathComponent
                message = ""
            } else {
                selected = data
                selectedName = url.lastPathComponent
                password = ""
                message = ""
            }
        } catch {
            if pickingProfile {
                selectedProfile = NXBootSigningProfileData()
                selectedProfileName = (selectedProfile != nil) ? "Using Embedded Profile" : "Choose Profile (.mobileprovision)"
            } else {
                selected = nil
                selectedName = "Choose Certificate (.p12)"
                password = ""
            }
            message = error.localizedDescription
            UIAccessibility.post(notification: .announcement, argument: message)
        }
        updateControls()
    }
    
    @objc private func save() {
        guard !working else {
            return
        }
        guard let data = selected else {
            showMessage("Choose a certificate first.", isError: true)
            return
        }
        guard let profile = selectedProfile ?? NXBootSigningProfileData() else {
            showMessage("Choose a .mobileprovision profile first.", isError: true)
            return
        }
        
        recoveryController.view.endEditing(true)
        working = true
        updateControls()
        let pass = password
        showMessage("Validating certificate…")
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                var validationError: NSError?
                guard NXBootValidateSigningIdentity(data, pass, profile, Bundle.main.bundleIdentifier ?? "", Date(), &validationError) != nil else {
                    throw validationError ?? NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Signing certificate validation failed."])
                }
                let defaults = UserDefaults.standard
                let oldData = defaults.object(forKey: "LCCertificateData")
                let oldPassword = defaults.object(forKey: "LCCertificatePassword")
                let oldProfile = defaults.object(forKey: "LCProfileData")
                NXBootSigningSetCredential(data, pass)
                NXBootSigningSetProfileData(profile)
                if !CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication) {
                    if let oldData {
                        defaults.set(oldData, forKey: "LCCertificateData")
                    } else {
                        defaults.removeObject(forKey: "LCCertificateData")
                    }
                    if let oldPassword {
                        defaults.set(oldPassword, forKey: "LCCertificatePassword")
                    } else {
                        defaults.removeObject(forKey: "LCCertificatePassword")
                    }
                    if let oldProfile {
                        defaults.set(oldProfile, forKey: "LCProfileData")
                    } else {
                        defaults.removeObject(forKey: "LCProfileData")
                    }
                    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
                    throw NSError(domain: "org.emexlabs.nyxian.boot-signing", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not save the signing certificate. Please try again."])
                }
            } catch {
                failure = error
            }
            
            DispatchQueue.main.async {
                self.working = false
                self.updateControls()
                if let failure {
                    self.showMessage(failure.localizedDescription, isError: true);
                    return
                }
                self.password = ""
                self.selected = nil
                self.canvas.onPasswordChanged = nil
                self.recoveryController.enterRecovery(withHeader: "Preparing boot", instructions: "Certificate saved.", footer: nil, items: [], onSelect: nil, onMove: nil)
                self.imported()
            }
        }
    }
}
