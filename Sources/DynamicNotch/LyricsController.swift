// Copyright (c) 2026 Dio465. MIT License.

import Combine
import DynamicNotchCore
import Foundation

@MainActor
final class LyricsController: ObservableObject {
    static let shared = LyricsController()

    @Published private(set) var isOn = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var plain = ""
    @Published private(set) var source = ""

    enum Phase: String {
        case idle
        case loading
        case synced
        case plain
        case none
    }

    private var memory: [String: LyricsDocument] = [:]
    private var requestID = 0
    private var debounce: Task<Void, Never>?
    private var watchedKey = ""
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private init() {
        memory = Self.loadDisk()
    }

    func toggle() {
        isOn.toggle()
        if isOn { scheduleFetch(forceNone: true) }
    }

    func lyricsTime(at date: Date) -> Double {
        MediaController.shared.interpolatedPosition(at: date) + SettingsStore.shared.lyricsOffset
    }

    func seek(toLine time: Double) {
        let target = time - SettingsStore.shared.lyricsOffset
        MediaController.shared.seek(to: target)
    }

    func noteTrackChanged() {
        guard isOn else { return }
        scheduleFetch(forceNone: false)
    }

    private func scheduleFetch(forceNone: Bool) {
        let media = MediaController.shared
        guard isOn, media.hasMedia else { return }
        let key = "\(media.artist)|\(media.title)"
        if !forceNone, key == watchedKey, phase != .idle, phase != .loading { return }
        if let cached = memory[key], cached.kind != .none, !forceNone || cached.kind == .synced {
            apply(cached)
            watchedKey = key
            return
        }
        watchedKey = key
        phase = .loading
        lines = []
        plain = ""
        source = ""
        debounce?.cancel()
        let artist = media.artist
        let title = media.title
        let album = media.album
        let duration = media.duration
        requestID += 1
        let id = requestID
        debounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            let document = await self.fetch(title: title, artist: artist, album: album, duration: duration)
            guard id == self.requestID else { return }
            self.memory[key] = document
            if document.kind != .none { self.persist() }
            self.apply(document)
        }
    }

    private func apply(_ document: LyricsDocument) {
        switch document.kind {
        case .synced:
            phase = .synced
            lines = document.lines
            plain = ""
        case .plain:
            phase = .plain
            lines = []
            plain = document.plain
        case .none:
            phase = .none
            lines = []
            plain = ""
        }
        source = document.source
    }

    private func fetch(title: String, artist: String, album: String, duration: Double) async -> LyricsDocument {
        var plainBackup = ""
        if let kpoe = await fetchKPOE(title: title, artist: artist, album: album, duration: duration) {
            if let synced = kpoe.synced { return synced }
            if kpoe.durationMatches { plainBackup = kpoe.plain }
        }
        let cleanTitle = LyricsParser.cleanTitle(title)
        let mainArtist = LyricsParser.firstArtist(artist)
        if let direct = await fetchLRCLIB(
            path: "get",
            items: [
                URLQueryItem(name: "artist_name", value: artist),
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "album_name", value: album),
            ],
            duration: duration,
            search: false
        ) {
            return direct
        }
        if let searched = await fetchLRCLIB(
            path: "search",
            items: [
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "artist_name", value: mainArtist),
            ],
            duration: duration,
            search: true
        ) {
            return searched
        }
        if let fuzzy = await fetchLRCLIB(
            path: "search",
            items: [URLQueryItem(name: "q", value: "\(cleanTitle) \(mainArtist)")],
            duration: duration,
            search: true
        ) {
            return fuzzy
        }
        if !plainBackup.isEmpty {
            return LyricsDocument(kind: .plain, lines: [], plain: plainBackup, source: "LyricsPlus (plain)")
        }
        return .unavailable
    }

    private func fetchKPOE(title: String, artist: String, album: String, duration: Double) async -> LyricsParser.KPOEParse? {
        let mirrors = ["https://lyricsplus.binimum.org", "https://lyricsplus.atomix.one"]
        for mirror in mirrors {
            var items = [
                URLQueryItem(name: "title", value: title),
                URLQueryItem(name: "artist", value: artist),
                URLQueryItem(name: "album", value: album),
                URLQueryItem(name: "source", value: "apple,lyricsplus,musixmatch,spotify,musixmatch-word"),
            ]
            if duration > 0 {
                items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
            }
            guard let url = Self.url(base: mirror, path: "/v2/lyrics/get", items: items) else { continue }
            switch await data(from: url) {
            case .failed:
                continue
            case .status(let code, _) where code != 200:
                continue
            case .status(_, let body):
                return LyricsParser.parseKPOE(body, targetDuration: duration)
            }
        }
        return nil
    }

    private func fetchLRCLIB(path: String, items: [URLQueryItem], duration: Double, search: Bool) async -> LyricsDocument? {
        var items = items
        if !search, duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        guard let url = Self.url(base: "https://lrclib.net", path: "/api/\(path)", items: items) else { return nil }
        switch await data(from: url) {
        case .failed, .status(404, _):
            return nil
        case .status(let code, _) where code != 200:
            return nil
        case .status(_, let body):
            if search { return LyricsParser.parseLRCLIBSearch(body, targetDuration: duration) }
            return LyricsParser.parseLRCLIBObject(body, targetDuration: duration)
        }
    }

    private enum HTTPBody {
        case failed
        case status(Int, Data)
    }

    private func data(from url: URL) async -> HTTPBody {
        var request = URLRequest(url: url)
        request.setValue("Dynamic Notch (macOS)", forHTTPHeaderField: "Lrclib-Client")
        request.setValue("DynamicNotch/0.1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (body, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return .status(code, body)
        } catch {
            Log.write("Lyrics request failed: \(error.localizedDescription)")
            return .failed
        }
    }

    private static func url(base: String, path: String, items: [URLQueryItem]) -> URL? {
        var components = URLComponents(string: base + path)
        components?.queryItems = items
        return components?.url
    }

    private func persist() {
        let keep = memory.filter { $0.value.kind != .none }
        let trimmed = Dictionary(uniqueKeysWithValues: keep.prefix(150).map { ($0.key, $0.value) })
        let data = try? JSONEncoder().encode(trimmed)
        let url = Self.cacheURL
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data?.write(to: url, options: .atomic)
        }
    }

    private static func loadDisk() -> [String: LyricsDocument] {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: LyricsDocument].self, from: data)
        else { return [:] }
        return decoded
    }

    private static var cacheURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("DynamicNotch/lyrics.json")
    }
}
