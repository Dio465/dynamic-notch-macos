// Copyright (c) 2026 Dio465. MIT License.

import Combine
import Foundation
import ServiceManagement

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published private(set) var displayMode: DisplayMode
    @Published var lyricsOffset: Double
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var loginMessage: String = ""

    private let defaults = UserDefaults.standard

    private init() {
        if let raw = defaults.string(forKey: Keys.mode), let mode = DisplayMode(rawValue: raw) {
            displayMode = mode
        } else {
            displayMode = NotchMetrics.hasHardwareNotch ? .notch : .floating
        }
        let storedOffset = defaults.object(forKey: Keys.offset) as? Double ?? 0
        lyricsOffset = min(2, max(-2, storedOffset))
        launchAtLogin = SMAppService.mainApp.status == .enabled
        loginMessage = Self.message(for: SMAppService.mainApp.status)
    }

    func setDisplayMode(_ mode: DisplayMode) {
        displayMode = mode
        defaults.set(mode.rawValue, forKey: Keys.mode)
        NotificationCenter.default.post(name: .dynamicNotchDisplayMode, object: nil)
    }

    func setLyricsOffset(_ value: Double) {
        let clamped = min(2, max(-2, value))
        lyricsOffset = clamped
        defaults.set(clamped, forKey: Keys.offset)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Log.write("Login item failed: \(error.localizedDescription)")
            loginMessage = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if loginMessage.isEmpty || SMAppService.mainApp.status != .notRegistered {
            loginMessage = Self.message(for: SMAppService.mainApp.status)
        }
    }

    private static func message(for status: SMAppService.Status) -> String {
        switch status {
        case .enabled:
            return "Dynamic Notch opens when you log in. It should live in /Applications."
        case .requiresApproval:
            return "Approve Dynamic Notch in System Settings → General → Login Items."
        case .notFound:
            return "macOS could not find the app. Move Dynamic Notch into /Applications and try again."
        case .notRegistered:
            return ""
        @unknown default:
            return ""
        }
    }

    private enum Keys {
        static let mode = "displayMode"
        static let offset = "lyricsOffset"
    }
}

extension Notification.Name {
    static let dynamicNotchDisplayMode = Notification.Name("com.dio465.dynamicnotch.displayMode")
}
