import Foundation
import SenseiCore

/// Files in ~/Library/Application Support/Sensei: config.json, log.jsonl, feedback.jsonl.
final class Store {
    let dir: URL
    var configURL: URL { dir.appendingPathComponent("config.json") }
    var logURL: URL { dir.appendingPathComponent("log.jsonl") }
    var feedbackURL: URL { dir.appendingPathComponent("feedback.jsonl") }

    private let queue = DispatchQueue(label: "sensei.store")   // log writes never block the tap
    private var lastConfigMTime: Date?
    private var pollTimer: Timer?

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sensei")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // MARK: config

    /// nil = no file yet. Throws when the file exists but doesn't decode.
    func loadConfig() throws -> Config? {
        guard let data = try? Data(contentsOf: configURL) else { return nil }
        lastConfigMTime = mtime(configURL)
        return try JSONDecoder().decode(Config.self, from: data)
    }

    func saveConfig(_ c: Config) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(c) else { return }
        try? data.write(to: configURL, options: .atomic)
        lastConfigMTime = mtime(configURL)
    }

    /// Keeps a broken config for inspection, so a fresh one can be written.
    func quarantineConfig() {
        let bad = dir.appendingPathComponent("config.bad.json")
        try? FileManager.default.removeItem(at: bad)
        try? FileManager.default.moveItem(at: configURL, to: bad)
    }

    /// Hot reload: polls the file's modification time once a second. Polling (not a file
    /// watcher) because editors replace files in different ways, and this catches them all.
    func watchConfig(_ onChange: @escaping @MainActor () -> Void) {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let m = self.mtime(self.configURL)
            if m != nil && m != self.lastConfigMTime {
                MainActor.assumeIsolated { onChange() }   // scheduled timers fire on main
            }
        }
    }

    private func mtime(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // MARK: log

    func append(_ records: [Record]) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let lines = records.compactMap { try? enc.encode($0) }
        appendLines(lines, to: logURL)
    }

    func appendFeedback(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        appendLines([data], to: feedbackURL)
    }

    private func appendLines(_ lines: [Data], to url: URL) {
        guard !lines.isEmpty else { return }
        queue.async {
            var blob = Data()
            for l in lines { blob.append(l); blob.append(0x0A) }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(blob)
                h.closeFile()
            } else {
                try? blob.write(to: url)
            }
        }
    }

    /// Today's score from the log, so a relaunch doesn't zero it.
    func todayScore(now: Double) -> Score {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return Score() }
        let today = Judge.localDay(now)
        let dec = JSONDecoder()
        var s = Score()
        for line in text.split(separator: "\n") {
            guard let r = try? dec.decode(Record.self, from: Data(line.utf8)), Judge.localDay(r.t) == today else { continue }
            if r.kind == .slow { s.slow += 1 }
            if r.kind == .obeyed { s.obeyed += 1 }
        }
        return s
    }
}
