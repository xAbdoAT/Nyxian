# Nyxian Custom Patch Notes (`xAbdoAT/Nyxian`)

Base: `emexlab/Nyxian` v0.12.1 (Swift 6.4.0 / LLVM 21 / iOS 27.0 SDK)  
Target Device: iPhone XS (A12), iOS 17.0+, TrollStore & Certificate dual-mode.

---

## 1. iOS 17.0 & A12 Hardware Support (Non-Stripping)
- **`Nyxian.xcodeproj/project.pbxproj`**: Lowered 8 `IPHONEOS_DEPLOYMENT_TARGET` entries from `18.0` to `17.0`.
- **`DyldHook.m` & `LCBootstrap.m`**: Replaced `assert(os_tpro_is_supported())` with `if (os_tpro_is_supported())` runtime guards so A12/iOS 17.0 works without removing TPRO on newer chips.
- **`PEKext.m` & `shimcache.m`**: Lowered kext `dependency.minVersion` to `16.0.0` and shim target triple to `apple-arm64-ios17.0`.
- **`keychain.m` & `surface.m`**: Added `ksurface == NULL` guards (`ksurface_sethostname` saves `LDEHostname` to `NSUserDefaults` instead of dereferencing `NULL`).
- **`SlotEntry.swift`**: Updated onboarding text to `iOS 17.0+`.

## 2. Smart Dual-Mode TrollStore + Certificate Support
- **`NXTrollStoreSupport.h/.m` & `NXBridge.h`**:
  - Detects TrollStore (`_TrollStore` marker + `trollstorehelper`).
  - Defaults `LDEUseTrollStoreInstall` to `YES` when TrollStore is detected, and disables/grays out the toggle when unavailable.
  - Signs with `ldid`, installs via `trollstorehelper install force`, and launches via `LSApplicationWorkspace`.
- **`supports/Nyxian.entitlements.plist` & `supports/ldid.entitlements.plist`**:
  - Added `com.apple.private.skip-library-validation` (omitted `dynamic-codesigning` which triggers AMFI launch kill on iOS 17).
- **`Info.plist`**: Added `trollstorehelper`, `ldid`, `tshelper` to `TSRootBinaries`.
- **`NXBuilder.swift`, `CodeSigCheck.swift`, `FileList.swift`, `FileList+iPad.swift`**:
  - Uses TrollStore install/launch path when `NXTrollStoreSupport.useTrollStoreMode()` is active; preserves full `.p12` certificate signing path when disabled or unavailable.
- **`BootSigning.swift`, `NXBootPolicy.m`, `BootViewController.swift`**:
  - Skips forced cert onboarding in TrollStore mode; adds `Signing Mode` & `Signing Certificate…` in TWRP Settings.
  - Bundles `ct_bypass` (`opa334/ChOma`) alongside `ldid` for TrollStore ROM signing, plus `NXForceSuperSlotNextBoot` fallback to `SuperSlot.dylib` if a ROM fails to boot.

## 3. Universal `SwiftUICore` Patcher & Launch Flash Fix
- **`NXTrollStoreSupport.m` & `NXBuilder.swift`**:
  - `patchSwiftUICoreIfNeededAtPath:` rewrites `LC_LOAD_WEAK_DYLIB` + `LC_DYLD_CHAINED_FIXUPS` (formats 1/2/3) so SwiftUI apps run on both iOS 17 and iOS 18+.
- **`NXProject.m` & `Shared/Templates/Application/**`**:
  - Added `CFBundleDisplayName`, `UILaunchScreen`, `UIStatusBarStyleLightContent`, and opaque `systemBackground` window backgrounds.

## 4. UI/UX Fixes & On-Demand SDK Downloader
- **`ImagePreviewViewController.swift`**: Added in-app image previewer for project assets.
- **`ContentView.swift`**: Added project icon display, `Change Icon` photo picker (preserving `NXBundleInfo`), `reloadData()` safety, multi-strategy `.zip` import, and taller sheet detents for smaller iPhone screens.
- **`ProjectTemplateSelectionView.swift`, `ProjectTemplatePicker.swift`, `ProjectCreationSheetView.swift`**: Safe theme/SF Symbol fallbacks while keeping all 4 upstream templates.
- **`NXBootstrap.m` & `ToolChainViewController.swift`**:
  - Hosts `iPhoneOS27.0.sdk.zip` & RootCA on `xAbdoAT/Nyxian` `dependencies` release (with `nyxian.app` fallback).
  - Added `Install Mode -> Use TrollStore Installer` toggle and `SDK & Dependencies -> Download / Reinstall iOS SDK` with live `URLSessionDownloadDelegate` progress.

## 5. Fast CI & Prebuilt Toolchain
- **`.github/workflows/build-toolchain.yml`**: 2-stage builder publishing Swift `6.4.0` `CoreCompilerSupportLibs-6.4.0.tar.gz`, `ldid`, and `TrollStore.tar` to `ci-toolchain` release.
- **`.github/workflows/build.yml` & `Makefile`**: Uses prebuilt `ci-toolchain` + cache (~5–10 min builds instead of ~6 hours), and bundles `ldid`, `trollstorehelper`, and `ct_bypass`.

## 6. Community Fork Ports
- **`SuSuDear/emexDE`**: `.default` keyboard type for non-ASCII input and `scrollSelectionAboveKeyboardIfNeeded()` in `CodeEditor.swift` / `CodeEditorCoordinator.swift`.
- **`sr-hawk/Nyxian-swift64`**: Strip `-mllvm <opt>` before `ld64.lld` in `CCLinker.cpp`; preserve compiler/linker diagnostics when `mainSource` is nil in `NXBuilder+MDKPhaseRunner.swift`.
- **`doctoralvarez/Nyxian`**: `QOS_CLASS_USER_INITIATED` in `MDKPhaseRunner.m` and in-process `job.execute` fallback if `remoteCompiler` drops connection in `NXBuilder+MDKPhaseRunner.swift`.
