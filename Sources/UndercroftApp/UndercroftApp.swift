import AppKit
import SwiftUI

@main
struct UndercroftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // The app value lives for the whole process, so a plain constant keeps one model.
    private let model = ScanModel()

    var body: some Scene {
        WindowGroup("Undercroft") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1000, height: 700)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started with `swift run` there is no app bundle; make it a regular app with a Dock icon
        // and bring its window to the front.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
