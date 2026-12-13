// Copyright (c) 2026 Dio465. MIT License.

import SwiftUI

struct SettingsView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject private var media = MediaController.shared

    var body: some View {
        Form {
            Section("Now Playing") {
                Text(media.sourceDescription)
                if !media.statusNote.isEmpty {
                    Text(media.statusNote)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if media.bridgeAvailable {
                    Text("System-wide playback, including browsers.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Appearance") {
                Picker("Style", selection: Binding(
                    get: { settings.displayMode },
                    set: { settings.setDisplayMode($0) }
                )) {
                    Text("Hardware notch").tag(DisplayMode.notch)
                    Text("Floating pill").tag(DisplayMode.floating)
                }
                .pickerStyle(.radioGroup)
                if settings.displayMode == .notch && !NotchMetrics.hasHardwareNotch {
                    Text("This Mac has no hardware notch, so Dynamic Notch uses a floating pill.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Lyrics") {
                HStack {
                    Text("Offset")
                    Slider(value: Binding(
                        get: { settings.lyricsOffset },
                        set: { settings.setLyricsOffset($0) }
                    ), in: -2...2, step: 0.05)
                    Text(String(format: "%+.2f s", settings.lyricsOffset))
                        .font(.body.monospacedDigit())
                        .frame(width: 64, alignment: .trailing)
                }
                Text("Use a positive value when the words light up late, and a negative value when they arrive early.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Reset offset") { settings.setLyricsOffset(0) }
                    .disabled(settings.lyricsOffset == 0)
            }
            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))
                if !settings.loginMessage.isEmpty {
                    Text(settings.loginMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
                }
                Button("Quit Dynamic Notch") { AppActions.quit() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(12)
    }
}
