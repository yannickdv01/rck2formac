import AppKit
import SwiftUI

@MainActor
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    private let store = ProjectStore()
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        showMainWindow()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    private func showMainWindow() {
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = ContentView()
            .environmentObject(store)
            .frame(minWidth: 1_080, minHeight: 720)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_180, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Race Calibration Studio"
        window.contentView = NSHostingView(rootView: rootView)
        window.center()
        window.setFrameAutosaveName("RaceCalibrationStudio.MainWindow")
        window.makeKeyAndOrderFront(nil)
        mainWindow = window
    }
}

@main
enum RaceCalibrationStudioApp {
    @MainActor private static let appDelegate = AppLifecycleDelegate()

    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.regular)
        application.delegate = appDelegate
        application.run()
    }
}
