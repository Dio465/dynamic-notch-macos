// Copyright (c) 2026 Dio465. MIT License.

import Foundation

struct BridgeUpdate {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var elapsed: Double
    var rate: Double
    var playing: Bool
    var pid: Int32
    var timestamp: Double
    /// Nil when this update does not include artwork. Empty string clears it.
    var artworkBase64: String?
}

/// Talks to MediaRemote by asking /usr/bin/perl to load MediaBridge.
final class MediaBridgeClient {
    var onReady: (() -> Void)?
    var onUpdate: ((BridgeUpdate) -> Void)?
    var onExit: ((Int32) -> Void)?

    private var process: Process?
    private var buffer = ""
    private var stdout: Pipe?
    private var stderr: Pipe?
    private let queue = DispatchQueue(label: "com.dio465.dynamicnotch.bridge")

    func startStream() {
        queue.async { [weak self] in
            self?.launch(command: "stream", extras: [:])
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let process = self?.process, process.isRunning else { return }
            process.terminate()
        }
    }

    func send(command: Int) {
        DispatchQueue.global(qos: .userInitiated).async {
            Self.runOneShot(command: "send", extras: ["DN_COMMAND_ID": String(command)])
        }
    }

    func seek(seconds: Double) {
        DispatchQueue.global(qos: .userInitiated).async {
            Self.runOneShot(command: "seek", extras: ["DN_SEEK_SECONDS": String(seconds)])
        }
    }

    private func launch(command: String, extras: [String: String]) {
        guard let script = Self.resource("bridge", "pl"), let library = Self.resource("MediaBridge", "dylib") else {
            Log.write("Media bridge resources are missing from the app bundle.")
            DispatchQueue.main.async { self.onExit?(1) }
            return
        }
        if let existing = process, existing.isRunning {
            existing.terminate()
        }
        let stdout = Pipe()
        let stderr = Pipe()
        self.stdout = stdout
        self.stderr = stderr
        buffer = ""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, library.path]
        var environment = ProcessInfo.processInfo.environment
        environment["DN_COMMAND"] = command
        for (key, value) in extras { environment[key] = value }
        process.environment = environment
        process.standardOutput = stdout
        process.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.queue.async { self?.consume(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { Log.write(trimmed) }
        }
        process.terminationHandler = { [weak self] proc in
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                self?.onExit?(proc.terminationStatus)
            }
        }
        self.process = process
        do {
            try process.run()
        } catch {
            Log.write("Could not start /usr/bin/perl: \(error.localizedDescription)")
            DispatchQueue.main.async { self.onExit?(1) }
        }
    }

    private func consume(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        buffer.append(text)
        while let range = buffer.range(of: "\n") {
            let line = String(buffer[..<range.lowerBound])
            buffer = String(buffer[range.upperBound...])
            handle(line)
        }
    }

    private func handle(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["ok"] as? Bool) == true
        else { return }
        let event = object["event"] as? String ?? ""
        if event == "ready" {
            DispatchQueue.main.async { self.onReady?() }
            return
        }
        guard event == "update" else { return }
        let update = BridgeUpdate(
            title: object["title"] as? String ?? "",
            artist: object["artist"] as? String ?? "",
            album: object["album"] as? String ?? "",
            duration: object["duration"] as? Double ?? 0,
            elapsed: object["elapsed"] as? Double ?? 0,
            rate: object["rate"] as? Double ?? 0,
            playing: (object["playing"] as? Bool) ?? ((object["rate"] as? Double ?? 0) > 0.05),
            pid: Int32(object["pid"] as? Int ?? 0),
            timestamp: object["timestamp"] as? Double ?? Date().timeIntervalSince1970,
            artworkBase64: object.keys.contains("artwork") ? (object["artwork"] as? String ?? "") : nil
        )
        DispatchQueue.main.async { self.onUpdate?(update) }
    }

    private static func runOneShot(command: String, extras: [String: String]) {
        guard let script = resource("bridge", "pl"), let library = resource("MediaBridge", "dylib") else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, library.path]
        var environment = ProcessInfo.processInfo.environment
        environment["DN_COMMAND"] = command
        for (key, value) in extras { environment[key] = value }
        process.environment = environment
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            Log.write("Media command failed to start: \(error.localizedDescription)")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if process.isRunning { process.terminate() }
        }
        process.waitUntilExit()
    }

    private static func resource(_ name: String, _ ext: String) -> URL? {
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext) {
            return bundled
        }
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/\(name).\(ext)"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("\(name).\(ext)"),
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
