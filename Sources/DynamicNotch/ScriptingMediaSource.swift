// Copyright (c) 2026 Dio465. MIT License.
//
// Fallback for when the MediaRemote bridge cannot run. Reads and controls
// Spotify and Music through ScriptingBridge, and uses AppleScript if a
// ScriptingBridge read comes back empty.

import AppKit
import Foundation
import ScriptingBridge

struct ScriptSnapshot {
    enum Player: String {
        case spotify
        case music

        var bundleID: String {
            switch self {
            case .spotify: return "com.spotify.client"
            case .music: return "com.apple.Music"
            }
        }

        var displayName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            }
        }

        var scriptName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            }
        }
    }

    var player: Player
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var isPlaying: Bool
    var artwork: NSImage?
    var artworkURL: URL?
}

@objc protocol SpotifyTrackSB: NSObjectProtocol {
    @objc optional var name: String { get }
    @objc optional var artist: String { get }
    @objc optional var album: String { get }
    @objc optional var duration: Int { get }
    @objc optional var artworkUrl: String { get }
}

@objc protocol SpotifyAppSB: NSObjectProtocol {
    @objc optional var currentTrack: SpotifyTrackSB { get }
    @objc optional var playerPosition: Double { get }
    @objc optional var playerState: NSNumber { get }
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
}

@objc protocol MusicTrackSB: NSObjectProtocol {
    @objc optional var name: String { get }
    @objc optional var artist: String { get }
    @objc optional var album: String { get }
    @objc optional var duration: Double { get }
    @objc optional func artworks() -> SBElementArray
}

@objc protocol MusicArtworkSB: NSObjectProtocol {
    @objc optional var data: Data { get }
    @objc optional var rawData: Data { get }
}

@objc protocol MusicAppSB: NSObjectProtocol {
    @objc optional var currentTrack: MusicTrackSB { get }
    @objc optional var playerPosition: Double { get }
    @objc optional var playerState: NSNumber { get }
    @objc optional func playpause()
    @objc optional func nextTrack()
    @objc optional func previousTrack()
}

final class ScriptingMediaSource {
    private(set) var player: ScriptSnapshot.Player?

    func snapshot() -> ScriptSnapshot? {
        let spotifyRunning = Self.isRunning(.spotify)
        let musicRunning = Self.isRunning(.music)
        let spotify = spotifyRunning ? read(.spotify) : nil
        let music = musicRunning ? read(.music) : nil
        let chosen: ScriptSnapshot?
        if spotify?.isPlaying == true {
            chosen = spotify
        } else if music?.isPlaying == true {
            chosen = music
        } else {
            chosen = spotify ?? music
        }
        player = chosen?.player
        return chosen
    }

    func toggle() {
        guard let player else { return }
        if !sendBridge(player, command: .toggle) {
            Self.appleScript("tell application \"\(player.scriptName)\" to playpause")
        }
    }

    func next() {
        guard let player else { return }
        if !sendBridge(player, command: .next) {
            Self.appleScript("tell application \"\(player.scriptName)\" to next track")
        }
    }

    func previous() {
        guard let player else { return }
        if !sendBridge(player, command: .previous) {
            Self.appleScript("tell application \"\(player.scriptName)\" to previous track")
        }
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let clamped = max(0, seconds)
        if !sendBridge(player, command: .seek(clamped)) {
            let value = String(format: "%.3f", clamped)
            Self.appleScript("tell application \"\(player.scriptName)\" to set player position to \(value)")
        }
    }

    // MARK: - Reading

    private func read(_ player: ScriptSnapshot.Player) -> ScriptSnapshot? {
        guard let app = SBApplication(bundleIdentifier: player.bundleID),
              let track = app.value(forKey: "currentTrack") as? SBObject
        else { return appleScriptSnapshot(player) }
        let name = track.value(forKey: "name") as? String ?? ""
        if name.isEmpty { return appleScriptSnapshot(player) }
        let artist = track.value(forKey: "artist") as? String ?? ""
        let album = track.value(forKey: "album") as? String ?? ""
        let position = (app.value(forKey: "playerPosition") as? NSNumber)?.doubleValue ?? 0
        let playing = Self.isPlayingValue(app.value(forKey: "playerState"))
        switch player {
        case .spotify:
            let durationMS = (track.value(forKey: "duration") as? NSNumber)?.doubleValue ?? 0
            let artworkURL = (track.value(forKey: "artworkUrl") as? String).flatMap(URL.init(string:))
            return ScriptSnapshot(
                player: .spotify,
                title: name,
                artist: artist,
                album: album,
                duration: durationMS > 0 ? durationMS / 1000 : 0,
                position: position,
                isPlaying: playing,
                artwork: nil,
                artworkURL: artworkURL
            )
        case .music:
            let duration = (track.value(forKey: "duration") as? NSNumber)?.doubleValue ?? 0
            var image: NSImage?
            if let artworks = track.value(forKey: "artworks") as? SBElementArray, artworks.count > 0,
               let first = artworks.object(at: 0) as? NSObject {
                let data = first.value(forKey: "rawData") as? Data ?? first.value(forKey: "data") as? Data
                if let data { image = NSImage(data: data) }
            }
            return ScriptSnapshot(
                player: .music,
                title: name,
                artist: artist,
                album: album,
                duration: duration,
                position: position,
                isPlaying: playing,
                artwork: image,
                artworkURL: nil
            )
        }
    }

    private func appleScriptSnapshot(_ player: ScriptSnapshot.Player) -> ScriptSnapshot? {
        let artLine: String
        if player == .spotify {
            artLine = """
                set art to ""
                try
                    set art to artwork url of t
                end try
            """
        } else {
            artLine = "set art to \"\""
        }
        let source = """
        tell application "\(player.scriptName)"
            if not running then return ""
            try
                set t to current track
                \(artLine)
                return (player state as string) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (duration of t as string) & linefeed & (player position as string) & linefeed & art
            on error
                return ""
            end try
        end tell
        """
        guard let text = Self.appleScript(source), !text.isEmpty else { return nil }
        let parts = text.components(separatedBy: "\n")
        guard parts.count >= 6 else { return nil }
        let durationRaw = Double(parts[4]) ?? 0
        let duration = player == .spotify ? durationRaw / 1000 : durationRaw
        let artText = parts.dropFirst(6).joined(separator: "\n")
        let artworkURL = player == .spotify ? URL(string: artText) : nil
        return ScriptSnapshot(
            player: player,
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            duration: duration,
            position: Double(parts[5]) ?? 0,
            isPlaying: Self.isPlayingText(parts[0]),
            artwork: nil,
            artworkURL: artworkURL
        )
    }

    // MARK: - Commands

    private enum Command {
        case toggle
        case next
        case previous
        case seek(Double)
    }

    private func sendBridge(_ player: ScriptSnapshot.Player, command: Command) -> Bool {
        guard Self.isRunning(player), let app = SBApplication(bundleIdentifier: player.bundleID) else { return false }
        switch command {
        case .toggle:
            Self.appleScript("tell application \"\(player.scriptName)\" to playpause")
        case .next:
            Self.appleScript("tell application \"\(player.scriptName)\" to next track")
        case .previous:
            Self.appleScript("tell application \"\(player.scriptName)\" to previous track")
        case .seek(let time):
            app.setValue(time, forKey: "playerPosition")
        }
        return true
    }

    private static func isRunning(_ player: ScriptSnapshot.Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).isEmpty
    }

    private static func isPlayingValue(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return isPlaying(number) }
        if let text = value as? String { return isPlayingText(text) }
        if let descriptor = value as? NSAppleEventDescriptor {
            if descriptor.enumCodeValue == 0x6B505350 { return true }
            if let text = descriptor.stringValue { return isPlayingText(text) }
        }
        return isPlayingText(String(describing: value ?? ""))
    }

    private static func isPlaying(_ value: NSNumber?) -> Bool {
        guard let value else { return false }
        let code = value.int64Value
        if code == 0x6B505350 { return true }
        if code == 0x6B505370 || code == 0x6B505353 { return false }
        return code == 1
    }

    private static func isPlayingText(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("pause") || lower.contains("stop") { return false }
        return lower.contains("play")
    }

    @discardableResult
    private static func appleScript(_ source: String) -> String? {
        var error: NSDictionary?
        let script = NSAppleScript(source: source)
        let result = script?.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? "AppleScript failed"
            Log.write(message)
        }
        return result?.stringValue
    }
}
