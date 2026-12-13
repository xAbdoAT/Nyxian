# Nyxian Roadmap & TODO (`xAbdoAT/Nyxian`)

## Completed from `doctoralvarez/Nyxian`
- [x] **Swift Builds & Progress**: `@State` macro fix for iOS 27 SDK (`ForkSDKPatches`), live `%` progress in toolbar (`XCodeButton`), `QOS_CLASS_USER_INITIATED` + `remoteCompiler` background fallback.
- [x] **Project & File Actions**: Long-press project -> Rename / Export `.ipa`, Select All / None + Paste in FileList, Copy All / Copy row in Issue Navigator.
- [x] **Safe Editor Tools**: Find & Replace (`UIFindInteraction` + toolbar button), Search in Project, Open Quickly, Format Document (`⌘I` + toolbar button), Go to Line (`⌘L`).

## Next Major Milestone
- [x] **PC-Side & In-App MCP Server**: Implemented `NXMCPServer.swift` (HTTP JSON-RPC 2.0, port `8377`, Bearer token, 35 on-device tools including `clean_cache`, `restart_app`, `reset_app_data`, `doctor`, `uninstall_app`, `list_dir`, `read_system_file`, `get_build_log`, smart crash logs, RootHide `run_command`), standalone `MCPServerViewController` (Guide/Tools/Logs sub-pages + Copy AI Prompt), and unified PC bridge `Tools/nyxian-mcp/nyxian_mcp.py` (with `pc_push_project`, `pc_pull_project`, `pc_git_*`, `device_*`).
- [ ] **MCP Phase 2 Enhancements**: Streaming SSE build logs, `zrrt/TrollAgent`-style network/MITM capture tools, and `MobAI-App/ios-builder` remote Xcode fallback if needed.

## Deferred / Skipped for Now (Revisit Only If Needed)
- [ ] **Full Swift/Clang Code Auto-Complete** (`doctoralvarez` 1.4–1.5, `libswiftIDE` + `ASTUnit::CodeComplete`): deferred to avoid heavy AST memory/CPU spikes on iPhone XS (A12).
- [ ] **Built-in GitHub REST Sync** (`doctoralvarez` 1.10, 1.16): deferred since PC + MCP workflow already has full `git` and `gh` CLI.
- [ ] **On-Device Debugger / Backtrace** (`doctoralvarez` 1.17): optional future addition.
- [ ] **App Extensions / Widgets / ReplayKit Broadcast Upload / `Metadata.appintents`** (`doctoralvarez` 2.2–2.4, 2.15): optional if building extensions on-device.
- [ ] **Swift Macro Plugin Server** (`sr-hawk` `da86c20`, 13 `host-plugin-libs` dylibs): requires rebuilding `LLVM-On-iOS` into `ci-toolchain`.
- [ ] **Skipped Intentionally**: Embedded Python 3.14 + R 4.6.2 runtime (heavy IPA bloat), App Store Connect / Xcode Cloud upload, `Switzach` jailed VM ROM on TrollStore/Relaxin.
