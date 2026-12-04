import Foundation
import SenseiCore

/// Files in ~/Library/Application Support/Sensei: config.json, log.jsonl, feedback.jsonl.
final class Store {
    let dir: URL
    var configURL: URL { dir.appendingPathComponent("config.json") }
    var logURL: URL { dir.appendingPathComponent("log.jsonl") }
    var feedbackURL: URL { dir.appendingPathComponent("feedback.jsonl") }
    var statusURL: URL { dir.appendingPathComponent("status.txt") }

    /// Plain-text health report for debugging: `cat status.txt`.
    func writeStatus(_ text: String) {
        try? text.write(to: statusURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: statusURL.path)
    }

    private let queue = DispatchQueue(label: "sensei.store")   // log writes never block the tap
    private var lastConfigMTime: Date?
    private var pollTimer: Timer?

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sensei")
        // Owner-only: the log and feedback describe how you use your Mac.
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        rotateLogIfBig()
    }

    /// Keeps log.jsonl under 2 MB: the old one becomes log.1.jsonl (replacing the previous).
    private func rotateLogIfBig() {
        let size = (try? FileManager.default.attributesOfItem(atPath: logURL.path))?[.size] as? Int ?? 0
        guard size > 2_000_000 else { return }
        let old = dir.appendingPathComponent("log.1.jsonl")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: logURL, to: old)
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
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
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
            // Refuse symlinks; create owner-only; modern throwing API (the old one crashes on disk-full).
            if let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType,
               type == .typeSymbolicLink { return }
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            guard let h = try? FileHandle(forWritingTo: url) else { return }
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: blob)
        }
    }

    /// Every record in the log (previous file first), in time order.
    func allRecords() -> [Record] {
        let dec = JSONDecoder()
        var out: [Record] = []
        for url in [dir.appendingPathComponent("log.1.jsonl"), logURL] {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                if let r = try? dec.decode(Record.self, from: Data(line.utf8)) { out.append(r) }
            }
        }
        return out
    }

    /// stats.html: per-day totals and per-shortcut progress, built from the log. Opens in a browser.
    func writeStats(_ judge: Judge) -> URL {
        let recs = allRecords()
        var days: [String: (slow: Int, good: Int)] = [:]
        for r in recs {
            let d = Judge.localDay(r.t)
            if r.kind == .slow { days[d, default: (0, 0)].slow += 1 }
            if r.kind == .obeyed || r.kind == .used { days[d, default: (0, 0)].good += 1 }
        }
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        }
        let maxDay = max(1, days.values.map { max($0.slow, $0.good) }.max() ?? 1)
        let dayRows = days.keys.sorted().suffix(14).reversed().map { d -> String in
            let v = days[d]!
            let pct = v.slow + v.good == 0 ? 0 : 100 * v.good / (v.slow + v.good)
            return "<tr><td>\(d)</td><td><span class=b style='width:\(v.good * 160 / maxDay)px;background:#30d158'></span> \(v.good)</td>"
                + "<td><span class=b style='width:\(v.slow * 160 / maxDay)px;background:#ff453a'></span> \(v.slow)</td><td>\(pct)%</td></tr>"
        }.joined()
        let c = judge.config
        let shortcutRows = judge.misses.sorted { $0.value > $1.value }.map { (s, n) -> String in
            let status = c.muted.contains(s) ? "🔇 muted"
                : judge.isGraduated(s) ? "🎓 graduated"
                : (c.escalateAfter > 0 && (judge.missStreak[s] ?? 0) >= c.escalateAfter) ? "🔒 blocked until you use it"
                : "learning"
            return "<tr><td class=k>\(esc(s))</td><td>\(n)</td><td>\(judge.useStreak[s] ?? 0)\(c.graduateAfter > 0 ? " / \(c.graduateAfter)" : "")</td><td>\(status)</td></tr>"
        }.joined()
        let html = """
        <!doctype html><meta charset=utf-8><title>Sensei stats</title>
        <style>body{font:15px -apple-system,sans-serif;max-width:680px;margin:30px auto;padding:0 16px;color:#222}
        @media(prefers-color-scheme:dark){body{background:#1c1c1e;color:#eee}}
        table{border-collapse:collapse;width:100%;margin-bottom:28px}td,th{text-align:left;padding:5px 8px;border-bottom:1px solid #8884}
        .b{display:inline-block;height:10px;border-radius:3px;vertical-align:middle}.k{font:600 17px Menlo,monospace}</style>
        <h1>🥋 Sensei</h1>
        <h2>Shortcuts</h2><table><tr><th>Shortcut</th><th>Missed</th><th>Used in a row</th><th>Status</th></tr>\(shortcutRows.isEmpty ? "<tr><td colspan=4>Nothing yet</td></tr>" : shortcutRows)</table>
        <h2>Last 14 days</h2><table><tr><th>Day</th><th>Keys ✓</th><th>Slow way ✗</th><th>Keys %</th></tr>\(dayRows)</table>
        <p style=color:#888>Built from log.jsonl, \(Date()). Shortcuts and counts only: no typed text, no titles.</p>
        """
        let url = dir.appendingPathComponent("stats.html")
        try? html.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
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
            if r.kind == .obeyed || r.kind == .used { s.obeyed += 1 }
        }
        return s
    }
}
