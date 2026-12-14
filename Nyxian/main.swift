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
        setenv("NYXIAN_DATA_DIR", args[idx + 1], 1)
    }
    if let fwPath = Bundle.main.privateFrameworksURL?.appendingPathComponent("SuperSlot.dylib").path,
       dlopen(fwPath, RTLD_NOW) != nil,
       let serverClass = NSClassFromString("NXMCPServer") as? NSObject.Type {
        _ = serverClass.perform(NSSelectorFromString("startHeadless"))
        CFRunLoopRun()
    }
    exit(1)
} else {
    UIApplicationMain(
        CommandLine.argc,
        CommandLine.unsafeArgv,
        nil,
        NSStringFromClass(AppDelegate.self)
    )
}
