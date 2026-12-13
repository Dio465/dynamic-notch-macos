// Copyright (c) 2026 Dio465. MIT License.
//
// Word-synced lyrics parsing, ported from the Linux Dynamic Notch (DynamicNotch.qml).
// Timings are seconds. LyricsPlus syllable times arrive in milliseconds and are converted here.

import Foundation

public struct LyricSyllable: Equatable, Codable, Sendable {
    public var time: Double
    public var duration: Double
    public var text: String

    public init(time: Double, duration: Double, text: String) {
        self.time = time
        self.duration = duration
        self.text = text
    }
}

public struct LyricWord: Equatable, Codable, Sendable {
    public var syllables: [LyricSyllable]

    public init(syllables: [LyricSyllable]) {
        self.syllables = syllables
    }
}

public struct LyricLine: Equatable, Codable, Sendable {
    public var index: Int
    public var time: Double
    public var text: String
    public var words: [LyricWord]

    public init(index: Int, time: Double, text: String, words: [LyricWord]) {
        self.index = index
        self.time = time
        self.text = text
        self.words = words
    }
}

public enum LyricsKind: String, Equatable, Codable, Sendable {
    case synced
    case plain
    case none
}

public struct LyricsDocument: Equatable, Codable, Sendable {
    public var kind: LyricsKind
    public var lines: [LyricLine]
    public var plain: String
    public var source: String

    public init(kind: LyricsKind, lines: [LyricLine], plain: String, source: String) {
        self.kind = kind
        self.lines = lines
        self.plain = plain
        self.source = source
    }

    public static let unavailable = LyricsDocument(kind: .none, lines: [], plain: "", source: "")
}

public struct LRCLIBRecord: Equatable, Sendable {
    public var duration: Double
    public var syncedLyrics: String?
    public var plainLyrics: String?

    public init(duration: Double, syncedLyrics: String?, plainLyrics: String?) {
        self.duration = duration
        self.syncedLyrics = syncedLyrics
        self.plainLyrics = plainLyrics
    }
}

public enum LyricsParser {
    /// A different recording (live, remix, radio edit) usually differs by more than about two seconds.
    public static let durationTolerance: Double = 2.0

    public static func currentLineIndex(in lines: [LyricLine], at time: Double) -> Int {
        guard !lines.isEmpty else { return -1 }
        var lo = 0
        var hi = lines.count - 1
        var found = -1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if lines[mid].time <= time {
                found = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return found
    }

    public static func cleanTitle(_ title: String) -> String {
        var text = title
        let paren = #"\s*[\[(][^)\]]*(?:feat|ft\.|with |remaster|live|version|edit|mix|mono|stereo|deluxe|bonus|radio|explicit)[^)\]]*[)\]]"#
        let dash = #"\s+-\s+.*(?:remaster|live|version|edit|mix|mono|stereo|deluxe|bonus|single|radio|feat).*$"#
        text = replacingRegex(paren, in: text, options: [.regularExpression, .caseInsensitive])
        text = replacingRegex(dash, in: text, options: [.regularExpression, .caseInsensitive])
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func firstArtist(_ artist: String) -> String {
        let pattern = #"\s*(?:,|;|&| feat\.? | ft\.? | x )\s*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return artist.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let range = NSRange(artist.startIndex..., in: artist)
        let parts = regex.stringByReplacingMatches(in: artist, range: range, withTemplate: "\u{1}")
            .split(separator: "\u{1}", omittingEmptySubsequences: false)
        return String(parts.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Vowel groups, used when a line has a start time but no per-word timings.
    public static func syllableCount(_ word: String) -> Int {
        let pattern = "[aeiouyàâäéèêëîïôöùûüÿœæ]+"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return 1
        }
        let range = NSRange(word.startIndex..., in: word)
        let count = regex.numberOfMatches(in: word, range: range)
        return max(1, count)
    }

    public static func wordsSpreading(_ text: String, from start: Double, duration: Double) -> [LyricWord] {
        let pieces = text.split { $0.isWhitespace }.map(String.init).filter { !$0.isEmpty }
        let words = pieces.isEmpty ? ["♪"] : pieces
        let counts = words.map { syllableCount($0) }
        let total = max(1, counts.reduce(0, +))
        let per = max(0, duration) / Double(total)
        var cursor = start
        return zip(words, counts).map { word, count in
            let slice = max(0.05, Double(count) * per)
            let syllable = LyricSyllable(time: cursor, duration: slice, text: word)
            cursor += Double(count) * per
            return LyricWord(syllables: [syllable])
        }
    }

    public static func parseLRC(_ text: String) -> [LyricLine] {
        var rows: [(time: Double, text: String)] = []
        let stamp = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let range = NSRange(line.startIndex..., in: line)
            var times: [Double] = []
            stamp?.enumerateMatches(in: line, range: range) { match, _, _ in
                guard let match, match.numberOfRanges >= 3,
                      let minuteRange = Range(match.range(at: 1), in: line),
                      let secondRange = Range(match.range(at: 2), in: line),
                      let minutes = Double(line[minuteRange])
                else { return }
                let secondsText = line[secondRange].replacingOccurrences(of: ":", with: ".")
                guard let seconds = Double(secondsText) else { return }
                times.append(minutes * 60 + seconds)
            }
            if times.isEmpty { continue }
            var body = replacingRegex(#"\[[^\]]*\]"#, in: line)
            body = replacingRegex(#"<[^>]*>"#, in: body)
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            for time in times {
                rows.append((time, body))
            }
        }
        rows = stableByTime(rows)
        var lines: [LyricLine] = []
        for (index, row) in rows.enumerated() {
            let gap = index + 1 < rows.count ? rows[index + 1].time - row.time : 6
            let text = row.text.isEmpty ? "♪" : row.text
            let estimated = min(gap * 0.95, max(0.6, Double(syllableCount(text)) * 0.22 + 0.1))
            let duration = max(0.3, estimated)
            lines.append(LyricLine(
                index: index,
                time: row.time,
                text: text,
                words: wordsSpreading(text, from: row.time, duration: duration)
            ))
        }
        return lines
    }

    public struct KPOEParse: Equatable, Sendable {
        public var synced: LyricsDocument?
        public var plain: String
        public var reportedDuration: Double?
        public var durationMatches: Bool
    }

    public static func parseKPOE(_ data: Data, targetDuration: Double) -> KPOEParse {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return KPOEParse(synced: nil, plain: "", reportedDuration: nil, durationMatches: false)
        }
        let reported = kpoeDuration(object)
        let matches = durationMatches(reported: reported, target: targetDuration)
        let plain = kpoePlain(object)
        guard matches else {
            return KPOEParse(synced: nil, plain: "", reportedDuration: reported, durationMatches: false)
        }
        guard let lyrics = object["lyrics"] as? [[String: Any]], !lyrics.isEmpty else {
            return KPOEParse(synced: nil, plain: plain, reportedDuration: reported, durationMatches: true)
        }
        let timed = lyrics.contains { number($0["time"]) ?? 0 > 0 }
        guard timed else {
            let document = plain.isEmpty ? nil : LyricsDocument(kind: .plain, lines: [], plain: plain, source: "LyricsPlus (plain)")
            return KPOEParse(synced: document, plain: plain, reportedDuration: reported, durationMatches: true)
        }
        let hasSyllables = lyrics.contains { syllableList($0) != nil }
        let sourceName = ((object["metadata"] as? [String: Any])?["source"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "LyricsPlus"
        let lines: [LyricLine]
        if hasSyllables {
            lines = kpoeWordLines(lyrics)
        } else {
            lines = kpoeLineTimed(lyrics)
        }
        guard !lines.isEmpty else {
            return KPOEParse(synced: nil, plain: plain, reportedDuration: reported, durationMatches: true)
        }
        let label = sourceName + (hasSyllables ? " (word sync)" : " (line sync)")
        let document = LyricsDocument(kind: .synced, lines: lines, plain: "", source: label)
        return KPOEParse(synced: document, plain: plain, reportedDuration: reported, durationMatches: true)
    }

    public static func parseLRCLIBObject(_ data: Data, targetDuration: Double) -> LyricsDocument? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let record = record(from: object)
        return document(from: record, targetDuration: targetDuration, requireMatch: true)
    }

    public static func parseLRCLIBSearch(_ data: Data, targetDuration: Double) -> LyricsDocument? {
        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let records = array.map { record(from: $0) }
        guard let best = bestRecord(records, targetDuration: targetDuration) else { return nil }
        return document(from: best, targetDuration: targetDuration, requireMatch: true)
    }

    public static func bestRecord(_ records: [LRCLIBRecord], targetDuration: Double) -> LRCLIBRecord? {
        func distance(_ record: LRCLIBRecord) -> Double {
            if targetDuration <= 0 || record.duration <= 0 { return 0 }
            return abs(record.duration - targetDuration)
        }
        let synced = records.filter { ($0.syncedLyrics?.isEmpty == false) }
        if let best = synced.min(by: { distance($0) < distance($1) }) {
            if targetDuration <= 0 || best.duration <= 0 || distance(best) <= durationTolerance {
                return best
            }
        }
        let plain = records.filter { ($0.plainLyrics?.isEmpty == false) }
        if let best = plain.min(by: { distance($0) < distance($1) }) {
            if targetDuration <= 0 || best.duration <= 0 || distance(best) <= durationTolerance {
                return best
            }
        }
        return nil
    }

    public static func durationMatches(reported: Double?, target: Double) -> Bool {
        guard let reported, reported > 0, target > 0 else { return true }
        return abs(reported - target) <= durationTolerance
    }

    // MARK: - Private

    private static func document(from record: LRCLIBRecord, targetDuration: Double, requireMatch: Bool) -> LyricsDocument? {
        if requireMatch && !durationMatches(reported: record.duration > 0 ? record.duration : nil, target: targetDuration) {
            return nil
        }
        if let synced = record.syncedLyrics, !synced.isEmpty {
            let lines = parseLRC(synced)
            if !lines.isEmpty {
                return LyricsDocument(kind: .synced, lines: lines, plain: "", source: "LRCLIB (line sync)")
            }
        }
        if let plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return LyricsDocument(kind: .plain, lines: [], plain: plain, source: "LRCLIB (plain)")
        }
        return nil
    }

    private static func record(from object: [String: Any]) -> LRCLIBRecord {
        LRCLIBRecord(
            duration: number(object["duration"]) ?? 0,
            syncedLyrics: object["syncedLyrics"] as? String,
            plainLyrics: object["plainLyrics"] as? String
        )
    }

    private static func kpoeDuration(_ object: [String: Any]) -> Double? {
        if let processing = object["processingTime"] as? [String: Any],
           let selected = processing["selectedSongMetadata"] as? [String: Any],
           let duration = number(selected["duration"]), duration > 0 {
            return duration
        }
        if let metadata = object["metadata"] as? [String: Any],
           let duration = number(metadata["duration"]), duration > 0 {
            return duration
        }
        return nil
    }

    private static func kpoePlain(_ object: [String: Any]) -> String {
        guard let lyrics = object["lyrics"] as? [[String: Any]] else { return "" }
        return lyrics.map { ($0["text"] as? String) ?? "" }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func syllableList(_ line: [String: Any]) -> [[String: Any]]? {
        let list = (line["syllabus"] as? [[String: Any]]) ?? (line["syllables"] as? [[String: Any]])
        guard let list, !list.isEmpty else { return nil }
        return list
    }

    private static func kpoeWordLines(_ lyrics: [[String: Any]]) -> [LyricLine] {
        var lines: [LyricLine] = []
        for line in lyrics {
            let start = (number(line["time"]) ?? 0) / 1000
            let text = (line["text"] as? String) ?? ""
            var words: [LyricWord] = []
            var current: [LyricSyllable] = []
            var open = false
            if let syllabus = syllableList(line) {
                for piece in syllabus {
                    if bool(piece["isBackground"]) { continue }
                    let raw = (piece["text"] as? String) ?? ""
                    let collapsed = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !collapsed.isEmpty {
                        let time = (number(piece["time"]) ?? 0) / 1000
                        let duration = max(0.05, (number(piece["duration"]) ?? 0) / 1000)
                        let parts = collapsed.split(separator: " ").map(String.init)
                        if parts.count > 1 {
                            let per = duration / Double(parts.count)
                            for (offset, part) in parts.enumerated() {
                                if offset > 0 || !open {
                                    if open {
                                        words.append(LyricWord(syllables: current))
                                        current = []
                                    }
                                    open = true
                                }
                                current.append(LyricSyllable(
                                    time: time + Double(offset) * per,
                                    duration: max(0.05, per),
                                    text: part
                                ))
                            }
                        } else {
                            if !open {
                                open = true
                                current = []
                            }
                            current.append(LyricSyllable(time: time, duration: duration, text: collapsed))
                        }
                    }
                    if raw.range(of: #"\s$"#, options: .regularExpression) != nil {
                        if open {
                            words.append(LyricWord(syllables: current))
                            current = []
                        }
                        open = false
                    }
                }
            }
            if open, !current.isEmpty {
                words.append(LyricWord(syllables: current))
            }
            if words.isEmpty {
                let duration = max(0.3, (number(line["duration"]) ?? 2000) / 1000)
                words = wordsSpreading(text.isEmpty ? "♪" : text, from: start, duration: duration)
            }
            lines.append(LyricLine(index: lines.count, time: start, text: text, words: words))
        }
        let ordered = lines.enumerated().sorted { lhs, rhs in
            if lhs.element.time == rhs.element.time { return lhs.offset < rhs.offset }
            return lhs.element.time < rhs.element.time
        }.map(\.element)
        return ordered.enumerated().map { offset, line in
            LyricLine(index: offset, time: line.time, text: line.text, words: line.words)
        }
    }

    private static func kpoeLineTimed(_ lyrics: [[String: Any]]) -> [LyricLine] {
        var rows: [(time: Double, text: String, duration: Double)] = []
        for line in lyrics {
            let time = (number(line["time"]) ?? 0) / 1000
            let text = ((line["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let duration = number(line["duration"]) ?? -1
            rows.append((time, text, duration > 0 ? duration / 1000 : -1))
        }
        let ordered = rows.enumerated().sorted { lhs, rhs in
            if lhs.element.time == rhs.element.time { return lhs.offset < rhs.offset }
            return lhs.element.time < rhs.element.time
        }.map(\.element)
        var lines: [LyricLine] = []
        for (index, row) in ordered.enumerated() {
            let gap = index + 1 < ordered.count ? ordered[index + 1].time - row.time : 6
            let text = row.text.isEmpty ? "♪" : row.text
            let estimated = min(gap * 0.95, max(0.6, Double(syllableCount(text)) * 0.22 + 0.1))
            let duration = max(0.3, row.duration > 0 ? row.duration : estimated)
            lines.append(LyricLine(
                index: index,
                time: row.time,
                text: text,
                words: wordsSpreading(text, from: row.time, duration: duration)
            ))
        }
        return lines
    }

    private static func stableByTime(_ rows: [(time: Double, text: String)]) -> [(time: Double, text: String)] {
        rows.enumerated().sorted { lhs, rhs in
            if lhs.element.time == rhs.element.time { return lhs.offset < rhs.offset }
            return lhs.element.time < rhs.element.time
        }.map(\.element)
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let flag = value as? Bool { return flag }
        return false
    }

    private static func replacingRegex(_ pattern: String, in text: String, options: NSString.CompareOptions = .regularExpression) -> String {
        text.replacingOccurrences(of: pattern, with: "", options: options)
    }
}
