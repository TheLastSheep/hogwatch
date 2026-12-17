import AppKit
import KernCore
import Darwin
import Foundation

private let cliArgs = Array(CommandLine.arguments.dropFirst())

if cliArgs.contains("--mcp") {
    let sema = DispatchSemaphore(value: 0)
    Task.detached(priority: .userInitiated) {
        let server = McpStdioServer()
        await server.runStdioLoop()
        sema.signal()
    }
    sema.wait()
    Darwin.exit(0)
}

if let dumpIdx = cliArgs.firstIndex(of: "--dump-screenshots") {
    let targetDir = (dumpIdx + 1 < cliArgs.count)
        ? cliArgs[dumpIdx + 1]
        : FileManager.default.currentDirectoryPath
    var exitCode: Int32?
    Task { @MainActor in
        exitCode = await ScreenshotDumper.run(outputDirectoryPath: targetDir)
    }
    while exitCode == nil {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    Darwin.exit(exitCode ?? 1)
}

MainActor.assumeIsolated {
    let startHidden = cliArgs.contains("--hidden")
    let app = NSApplication.shared
    let delegate = AppDelegate(startHidden: startHidden)
    app.delegate = delegate
    app.run()
}
