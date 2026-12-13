// Copyright (c) 2026 Dio465. MIT License.

import AppKit
import SwiftUI

enum AppActions {
    static var openSettings: () -> Void = {}
    static var quit: () -> Void = { NSApp.terminate(nil) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NotchPanelController?
    private var settingsWindow: NSWindow?
    private var settingsObserver: NSObjectProtocol?
    private let showSettingsName = Notification.Name("com.dio465.dynamicnotch.showSettings")

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.dio465.dynamicnotch"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty {
            DistributedNotificationCenter.default().postNotificationName(
                showSettingsName,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            NSApp.terminate(nil)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.write("Dynamic Notch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        AppActions.openSettings = { [weak self] in self?.showSettings() }
        AppActions.quit = { NSApp.terminate(nil) }
        settingsObserver = DistributedNotificationCenter.default().addObserver(
            forName: showSettingsName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.showSettings()
        }
        let panel = NotchPanelController()
        panel.start()
        self.panel = panel
        Task { @MainActor in
            MediaController.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            MediaController.shared.stop()
        }
        if let settingsObserver {
            DistributedNotificationCenter.default().removeObserver(settingsObserver)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if settingsWindow == nil {
            let host = NSHostingView(rootView: SettingsView())
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 520),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Dynamic Notch Settings"
            window.contentView = host
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@main
struct DynamicNotchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}
