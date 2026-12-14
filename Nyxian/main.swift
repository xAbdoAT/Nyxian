/*
 SPDX-License-Identifier: LicenseRef-EPSL-1.1

 Copyright (C) 2025 - 2026 emexlab

 This file is part of Nyxian.
*/

import Foundation
import UIKit

let args = CommandLine.arguments
if args.contains("--mcp-headless") {
    if let idx = args.firstIndex(of: "--data-dir"), idx + 1 < args.count {
        NXBootstrap.setOverrideRootPath(args[idx + 1])
    }
    NXBuilder.isHeadless = true
    NXMCPServer.shared.isHeadlessDaemon = true
    NXMCPServer.shared.reloadFromSharedConfig()
    NXMCPServer.shared.start()
    CFRunLoopRun()
    exit(0)
} else {
    UIApplicationMain(
        CommandLine.argc,
        CommandLine.unsafeArgv,
        nil,
        NSStringFromClass(AppDelegate.self)
    )
}
