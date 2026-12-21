// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import SwiftUI

@main
struct PulsarBarMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: AppStore?
    private var statusBarController: StatusBarController?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = AppStore()
        self.store = store
        store.onLanguageChanged = { [weak self] in
            self?.settingsWindow?.title = L10n.text("PulsarBar 偏好设置", "PulsarBar Preferences")
        }
        self.statusBarController = StatusBarController(store: store) { [weak self] in
            self?.openSettingsWindow()
        }
        store.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }

    private func openSettingsWindow() {
        guard let store else { return }
        if let existing = settingsWindow {
            existing.title = L10n.text("PulsarBar 偏好设置", "PulsarBar Preferences")
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 540),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("PulsarBar 偏好设置", "PulsarBar Preferences")
        window.isReleasedWhenClosed = false
        window.center()
        window.contentViewController = NSHostingController(rootView: SettingsView(store: store))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }
}
