// Copyright (c) 2026 Dio465. MIT License.

import XCTest
@testable import DynamicNotchCore

final class LyricsParserTests: XCTestCase {
    func testCleanTitleAndFirstArtist() {
        XCTAssertEqual(LyricsParser.cleanTitle("Yellow (Remastered)"), "Yellow")
        XCTAssertEqual(LyricsParser.cleanTitle("Yellow - Live at the BBC"), "Yellow")
        XCTAssertEqual(LyricsParser.firstArtist("Coldplay, feat. someone"), "Coldplay")
        XCTAssertEqual(LyricsParser.firstArtist("A & B"), "A")
        XCTAssertEqual(LyricsParser.firstArtist("A feat. B"), "A")
    }

    func testSyllableSpreadMatchesDuration() {
        let words = LyricsParser.wordsSpreading("Look at the stars", from: 10, duration: 2)
        XCTAssertEqual(words.count, 4)
        let end = (words.last?.syllables.last?.time ?? 0) + (words.last?.syllables.last?.duration ?? 0)
        XCTAssertEqual(end, 12, accuracy: 0.001)
        XCTAssertGreaterThan(words[0].syllables[0].duration, 0.05)
    }

    func testLRCParseAndIndex() {
        let lrc = """
        [ar:Coldplay]
        [00:01.00]First line
        [00:03.50]Second line
        [00:03.50][00:08.00]Shared
        """
        let lines = LyricsParser.parseLRC(lrc)
        XCTAssertEqual(lines.map(\.text), ["First line", "Second line", "Shared", "Shared"])
        XCTAssertEqual(lines[0].time, 1, accuracy: 0.001)
        XCTAssertEqual(lines[2].time, 3.5, accuracy: 0.001)
        XCTAssertEqual(lines[3].time, 8, accuracy: 0.001)
        XCTAssertEqual(LyricsParser.currentLineIndex(in: lines, at: 0), -1)
        XCTAssertEqual(LyricsParser.currentLineIndex(in: lines, at: 1), 0)
        XCTAssertEqual(LyricsParser.currentLineIndex(in: lines, at: 3.5), 2)
        XCTAssertEqual(LyricsParser.currentLineIndex(in: lines, at: 9), 3)
        XCTAssertEqual(lines[0].words.count, 2)
    }

    func testKPOEWordGroupingAndDurationGate() {
        let json = """
        {
          "metadata": {"source": "Apple"},
          "processingTime": {"selectedSongMetadata": {"duration": 180}},
          "lyrics": [{
            "time": 1000,
            "duration": 2000,
            "text": "Turn into something",
            "syllabus": [
              {"time": 1000, "duration": 400, "text": "Turn "},
              {"time": 1400, "duration": 200, "text": "in"},
              {"time": 1600, "duration": 300, "text": "to "},
              {"time": 1900, "duration": 500, "text": "you were "}
            ]
          }]
        }
        """.data(using: .utf8)!

        let match = LyricsParser.parseKPOE(json, targetDuration: 181)
        XCTAssertEqual(match.durationMatches, true)
        XCTAssertEqual(match.synced?.kind, .synced)
        XCTAssertEqual(match.synced?.source, "Apple (word sync)")
        let words = match.synced?.lines.first?.words ?? []
        XCTAssertEqual(words.count, 4)
        XCTAssertEqual(words[0].syllables.map(\.text), ["Turn"])
        XCTAssertEqual(words[1].syllables.map(\.text), ["in", "to"])
        XCTAssertEqual(words[2].syllables.map(\.text), ["you"])
        XCTAssertEqual(words[3].syllables.map(\.text), ["were"])
        XCTAssertEqual(words[0].syllables[0].time, 1, accuracy: 0.001)

        let miss = LyricsParser.parseKPOE(json, targetDuration: 200)
        XCTAssertFalse(miss.durationMatches)
        XCTAssertNil(miss.synced)
    }

    func testKPOELineSyncWithoutSyllables() {
        let json = """
        {"metadata": {"source": "Musixmatch"}, "lyrics": [
          {"time": 0, "duration": 1000, "text": "Hello there"},
          {"time": 1500, "duration": 1000, "text": "General"}
        ]}
        """.data(using: .utf8)!
        let parsed = LyricsParser.parseKPOE(json, targetDuration: 0)
        XCTAssertEqual(parsed.synced?.source, "Musixmatch (line sync)")
        XCTAssertEqual(parsed.synced?.lines.count, 2)
        XCTAssertEqual(parsed.synced?.lines[0].words.count, 2)
    }

    func testLRCLIBDurationWindow() {
        let near = LRCLIBRecord(duration: 181, syncedLyrics: "[00:01.00]Near", plainLyrics: nil)
        let far = LRCLIBRecord(duration: 190, syncedLyrics: "[00:01.00]Far", plainLyrics: "plain far")
        let plainNear = LRCLIBRecord(duration: 180.5, syncedLyrics: nil, plainLyrics: "just plain")
        XCTAssertEqual(LyricsParser.bestRecord([far, near], targetDuration: 180)?.syncedLyrics, near.syncedLyrics)
        XCTAssertNil(LyricsParser.bestRecord([far], targetDuration: 180))
        XCTAssertEqual(LyricsParser.bestRecord([far, plainNear], targetDuration: 180)?.plainLyrics, "just plain")

        let object = """
        {"duration": 180, "syncedLyrics": "[00:02.00]Line", "plainLyrics": "Line"}
        """.data(using: .utf8)!
        let document = LyricsParser.parseLRCLIBObject(object, targetDuration: 181.5)
        XCTAssertEqual(document?.kind, .synced)
        XCTAssertEqual(document?.lines.first?.text, "Line")
        XCTAssertNil(LyricsParser.parseLRCLIBObject(object, targetDuration: 190))

        let search = """
        [
          {"duration": 200, "syncedLyrics": "[00:01.00]No", "plainLyrics": "No"},
          {"duration": 100, "syncedLyrics": "[00:01.00]Yes", "plainLyrics": "Yes"}
        ]
        """.data(using: .utf8)!
        XCTAssertEqual(LyricsParser.parseLRCLIBSearch(search, targetDuration: 101)?.lines.first?.text, "Yes")
    }

    func testBackgroundSyllablesAreSkipped() {
        let json = """
        {"lyrics": [{"time": 500, "text": "Lead", "syllabus": [
          {"time": 500, "duration": 200, "text": "Lead"},
          {"time": 700, "duration": 200, "text": "bg", "isBackground": true}
        ]}]}
        """.data(using: .utf8)!
        let words = LyricsParser.parseKPOE(json, targetDuration: 0).synced?.lines.first?.words ?? []
        XCTAssertEqual(words.count, 1)
        XCTAssertEqual(words[0].syllables.map(\.text), ["Lead"])
    }
}
