// Copyright (c) 2026 Dio465. MIT License.

import Foundation

enum Log {
    private static let queue = DispatchQueue(label: "com.dio465.dynamicnotch.log")
    private static let fileURL: URL = {
        let logs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
        return (logs ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("DynamicNotch.log")
    }()

    static func write(_ message: String) {
        let line = "[\(timestamp())] \(message)\n"
        fputs(line, stderr)
        queue.async {
            let manager = FileManager.default
            if !manager.fileExists(atPath: fileURL.path) {
                try? manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                manager.createFile(atPath: fileURL.path, contents: nil)
            }
            trimIfNeeded()
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            if let data = line.data(using: .utf8) {
                try? handle.write(contentsOf: data)
            }
        }
    }

    private static func trimIfNeeded() {
        let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values?.fileSize, size > 256_000 else { return }
        guard let data = try? Data(contentsOf: fileURL), data.count > 128_000 else { return }
        let tail = data.suffix(128_000)
        try? tail.write(to: fileURL, options: .atomic)
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}
