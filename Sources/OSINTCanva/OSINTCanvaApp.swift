import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        if let iconImage = AppIconRenderer.renderIcon(size: 512) {
            NSApplication.shared.applicationIconImage = iconImage
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct RetehicMain {
    static func main() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--generate-icon"), idx + 2 < args.count {
            let iconsetPath = args[idx + 1]
            let appBundlePath = args[idx + 2]
            do {
                try AppIconRenderer.writeIconset(to: URL(fileURLWithPath: iconsetPath))
                if let icon = AppIconRenderer.renderIcon(size: 1024) {
                    NSWorkspace.shared.setIcon(icon, forFile: appBundlePath, options: [])
                }
                exit(0)
            } catch {
                fputs("Failed to generate iconset: \(error)\n", stderr)
                exit(1)
            }
        }

        RetehicApp.main()
    }
}

struct RetehicApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("retehic") {
            ContentView()
                .frame(minWidth: 560, idealWidth: 1040, minHeight: 420, idealHeight: 680)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1040, height: 680)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
    }
}
