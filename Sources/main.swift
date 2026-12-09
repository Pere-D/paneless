// Paneless – Entry point.
// https://github.com/0xUP3K0/paneless · MIT License

import Cocoa

// Debug: `Paneless --render-switcher <output dir>` renders the Alt-Tab switcher with sample windows into
// PNG files and quits – before anything else starts (no event taps, status item, prompts or windows).
if let flag = CommandLine.arguments.firstIndex(of: "--render-switcher") {
    let args = CommandLine.arguments
    let path = flag + 1 < args.count ? args[flag + 1] : "switcher-renders"
    let status = MainActor.assumeIsolated { SwitcherRenderHarness.run(outputPath: path) }
    exit(status)
}

// Debug: `Paneless --demo-switcher <seconds> <log file>` shows the real switcher with the real windows for a
// few seconds (as if the shortcut were held) and logs its layout and placement – nothing else starts.
if let flag = CommandLine.arguments.firstIndex(of: "--demo-switcher") {
    let args = CommandLine.arguments
    let seconds = flag + 1 < args.count ? (Double(args[flag + 1]) ?? 10) : 10
    let log = flag + 2 < args.count ? args[flag + 2] : "/tmp/paneless-demo.log"
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AltTabController.shared.debugDemo(seconds: seconds, logPath: log)
        app.run()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // Dock icon appears while the window is open
    withExtendedLifetime(delegate) { app.run() }
}
