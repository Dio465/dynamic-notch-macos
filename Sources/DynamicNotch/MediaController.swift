// Copyright (c) 2026 Dio465. MIT License.

import AppKit
import Foundation

enum MediaOrigin: String {
    case bridge
    case scripting
    case none
}

@MainActor
final class MediaController: ObservableObject {
    static let shared = MediaController()

    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var origin: MediaOrigin = .none
    @Published private(set) var sourceDescription = "Nothing is playing"
    @Published private(set) var bridgeAvailable = false
    @Published private(set) var statusNote = ""

    var hasMedia: Bool { !title.isEmpty }

    private let bridge = MediaBridgeClient()
    private let scripting = ScriptingMediaSource()
    private var anchorPosition: Double = 0
    private var anchorDate = Date()
    private var rate: Double = 0
    private var trackKey = ""
    private var artworkKey = ""
    private var bridgeReady = false
    private var usingFallback = false
    private var restartCount = 0
    private var pollTimer: Timer?
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        bridge.onReady = { [weak self] in
            guard let self else { return }
            self.bridgeReady = true
            self.bridgeAvailable = true
            self.usingFallback = false
            self.restartCount = 0
            self.origin = .bridge
            self.pollTimer?.invalidate()
            self.statusNote = ""
            Log.write("Now Playing bridge is ready.")
        }
        bridge.onUpdate = { [weak self] update in
            self?.apply(update)
        }
        bridge.onExit = { [weak self] status in
            self?.bridgeStopped(status: status)
        }
        bridge.startStream()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, !self.bridgeReady else { return }
            self.activateFallback(reason: "The system Now Playing bridge did not start. Spotify and Music are used instead.")
        }
    }

    func stop() {
        pollTimer?.invalidate()
        bridge.stop()
    }

    func interpolatedPosition(at date: Date = Date()) -> Double {
        let elapsed = anchorPosition + date.timeIntervalSince(anchorDate) * (isPlaying ? rate : 0)
        if duration > 0 { return min(max(0, elapsed), duration) }
        return max(0, elapsed)
    }

    func togglePlay() {
        isPlaying.toggle()
        rate = isPlaying ? max(rate, 1) : 0
        anchorPosition = interpolatedPosition()
        anchorDate = Date()
        if origin == .scripting {
            scripting.toggle()
        } else {
            bridge.send(command: 2)
        }
    }

    func next() {
        if origin == .scripting { scripting.next() } else { bridge.send(command: 4) }
    }

    func previous() {
        if origin == .scripting { scripting.previous() } else { bridge.send(command: 5) }
    }

    func seek(to time: Double) {
        let clamped = duration > 0 ? min(max(0, time), max(0, duration - 0.05)) : max(0, time)
        anchorPosition = clamped
        anchorDate = Date()
        if origin == .scripting {
            scripting.seek(to: clamped)
        } else {
            bridge.seek(seconds: clamped)
        }
    }

    // MARK: - Bridge

    private func apply(_ update: BridgeUpdate) {
        guard !usingFallback else { return }
        origin = .bridge
        let key = "\(update.artist)|\(update.title)|\(update.album)"
        let changed = key != trackKey
        trackKey = key
        title = update.title
        artist = update.artist
        album = update.album
        duration = max(0, update.duration)
        notePlayback(elapsed: update.elapsed, rate: update.rate, playing: update.playing, timestamp: update.timestamp, reset: changed)
        if let artwork = update.artworkBase64 {
            if artwork.isEmpty {
                self.artwork = nil
                artworkKey = ""
            } else if artwork != artworkKey {
                artworkKey = artwork
                decodeArtwork(artwork)
            }
        } else if changed {
            artwork = nil
            artworkKey = ""
        }
        let app = Self.applicationName(pid: update.pid)
        sourceDescription = title.isEmpty ? "Nothing is playing" : "Now Playing · \(app)"
    }

    private func bridgeStopped(status: Int32) {
        guard !usingFallback else { return }
        if !bridgeReady {
            activateFallback(reason: "The system Now Playing bridge stopped (exit \(status)). Spotify and Music are used instead.")
            return
        }
        restartCount += 1
        if restartCount > 3 {
            activateFallback(reason: "The system Now Playing bridge stopped repeatedly. Spotify and Music are used instead.")
            return
        }
        Log.write("Now Playing bridge exited (\(status)); restarting.")
        bridgeReady = false
        bridge.startStream()
    }

    private func activateFallback(reason: String) {
        guard !usingFallback else { return }
        usingFallback = true
        bridgeAvailable = false
        origin = .scripting
        statusNote = reason
        Log.write(reason)
        bridge.stop()
        pollScripting()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollScripting() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func pollScripting() {
        guard usingFallback else { return }
        guard let snapshot = scripting.snapshot() else {
            if title.isEmpty {
                origin = .scripting
                sourceDescription = "Nothing is playing"
            }
            isPlaying = false
            rate = 0
            return
        }
        origin = .scripting
        let key = "\(snapshot.artist)|\(snapshot.title)|\(snapshot.album)"
        let changed = key != trackKey
        trackKey = key
        title = snapshot.title
        artist = snapshot.artist
        album = snapshot.album
        duration = max(0, snapshot.duration)
        notePlayback(
            elapsed: snapshot.position,
            rate: snapshot.isPlaying ? 1 : 0,
            playing: snapshot.isPlaying,
            timestamp: Date().timeIntervalSince1970,
            reset: changed
        )
        if let image = snapshot.artwork {
            artwork = image
        } else if let url = snapshot.artworkURL {
            let token = url.absoluteString
            if token != artworkKey {
                artworkKey = token
                loadArtwork(url)
            }
        } else if changed {
            artwork = nil
            artworkKey = ""
        }
        sourceDescription = title.isEmpty ? "Nothing is playing" : "\(snapshot.player.displayName) · AppleScript"
    }

    private func notePlayback(elapsed: Double, rate: Double, playing: Bool, timestamp: Double, reset: Bool) {
        let sampleDate: Date
        if timestamp > 0, abs(Date().timeIntervalSince1970 - timestamp) < 30 {
            sampleDate = Date(timeIntervalSince1970: timestamp)
        } else {
            sampleDate = Date()
        }
        let predicted = anchorPosition + sampleDate.timeIntervalSince(anchorDate) * self.rate
        if reset || playing != isPlaying || abs(elapsed - predicted) > 0.2 {
            anchorPosition = max(0, elapsed)
            anchorDate = sampleDate
        }
        isPlaying = playing
        self.rate = playing ? (rate > 0.05 ? rate : 1) : 0
    }

    private func decodeArtwork(_ base64: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { return }
            DispatchQueue.main.async { self?.artwork = image }
        }
    }

    private func loadArtwork(_ url: URL) {
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let image = NSImage(data: data) else { return }
            DispatchQueue.main.async { self?.artwork = image }
        }.resume()
    }

    private static func applicationName(pid: Int32) -> String {
        guard pid > 0, let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else {
            return "System"
        }
        switch bundle {
        case "com.spotify.client": return "Spotify"
        case "com.apple.Music": return "Music"
        case "com.apple.Safari": return "Safari"
        case "com.google.Chrome": return "Chrome"
        case "com.microsoft.edgemac": return "Edge"
        case "org.mozilla.firefox": return "Firefox"
        case "com.brave.Browser": return "Brave"
        case "company.thebrowser.Browser": return "Arc"
        default:
            return bundle.split(separator: ".").last.map(String.init) ?? "System"
        }
    }
}
