# Nyxian Roadmap & TODO (`xAbdoAT/Nyxian`)

## Completed from `doctoralvarez/Nyxian`
- [x] **Swift Builds & Progress**: `@State` macro fix for iOS 27 SDK (`ForkSDKPatches`), live `%` progress in toolbar (`XCodeButton`), `QOS_CLASS_USER_INITIATED` + `remoteCompiler` background fallback.
- [x] **Project & File Actions**: Long-press project -> Rename / Export `.ipa`, Select All / None + Paste in FileList, Copy All / Copy row in Issue Navigator.
- [x] **Safe Editor Tools**: Find & Replace (`UIFindInteraction` + toolbar button), Search in Project, Open Quickly, Format Document (`⌘I` + toolbar button), Go to Line (`⌘L`).

## Next Major Milestone
- [ ] **PC-Side MCP Server**: Replace the old `emexede` SSH CLI (`nyxian_dev.py`) + ntfy workflow with an MCP server so AI agents on PC can inspect, edit, build, and read logs from Nyxian cleanly (using `kosaai/nyxian` `NXMCPServer.swift` and `sr-hawk` `nyxian://build` as references).

## Deferred / Skipped for Now (Revisit Only If Needed)
- [ ] **Full Swift/Clang Code Auto-Complete** (`doctoralvarez` 1.4–1.5, `libswiftIDE` + `ASTUnit::CodeComplete`): deferred to avoid heavy AST memory/CPU spikes on iPhone XS (A12).
- [ ] **Built-in GitHub REST Sync** (`doctoralvarez` 1.10, 1.16): deferred since PC + MCP workflow already has full `git` and `gh` CLI.
- [ ] **On-Device Debugger / Backtrace** (`doctoralvarez` 1.17): optional future addition.
- [ ] **App Extensions / Widgets / ReplayKit Broadcast Upload / `Metadata.appintents`** (`doctoralvarez` 2.2–2.4, 2.15): optional if building extensions on-device.
- [ ] **Swift Macro Plugin Server** (`sr-hawk` `da86c20`, 13 `host-plugin-libs` dylibs): requires rebuilding `LLVM-On-iOS` into `ci-toolchain`.
- [ ] **Skipped Intentionally**: Embedded Python 3.14 + R 4.6.2 runtime (heavy IPA bloat), App Store Connect / Xcode Cloud upload, `Switzach` jailed VM ROM on TrollStore/Relaxin.
