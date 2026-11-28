import Foundation
import SenseiCore

// Self-test for SenseiCore. Run: swift run SenseiCheck
// Case ids T1..T28 match the "Tests and acceptance" table in DESIGN.md.

var passed = 0, failed = 0
func check(_ id: String, _ ok: Bool, _ note: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { failed += 1; print("FAIL \(id) \(note())") }
}

let cmd = Mods.command, opt = Mods.option
let utc: (Double) -> String = { t in
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let c = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t))
    return "\(c.year!)-\(c.month!)-\(c.day!)"
}
func judge(_ modes: [RuleID: Mode] = [:]) -> Judge {
    var c = Config.starter
    for (r, m) in modes { c.modes[r.rawValue] = m }
    return Judge(config: c, dayKey: utc)
}
func key(_ code: Int, _ mods: Mods = []) -> Input { .key(code: code, mods: mods, isRepeat: false) }
let newWindow = Input.click(.menuItem(title: "New Window", shortcut: Shortcut([.shift, .command], "N")))
let t0 = 1_800_000_000.0   // some day, mid-day UTC

// T1-T6: reading shortcuts from AX menu attributes
check("T1", Shortcut.fromAXMenu(char: "n", glyph: nil, virtualKey: nil, axModifiers: 0)?.description == "⌘N")
check("T2", Shortcut.fromAXMenu(char: "N", glyph: nil, virtualKey: nil, axModifiers: 1)?.description == "⇧⌘N")
check("T3", Shortcut.fromAXMenu(char: "N", glyph: nil, virtualKey: nil, axModifiers: 8) == nil)
check("T4", Shortcut.fromAXMenu(char: "?", glyph: nil, virtualKey: nil, axModifiers: 0)?.description == "⇧⌘/")
check("T5", Shortcut.fromAXMenu(char: "", glyph: 0x64, virtualKey: nil, axModifiers: 2)?.description == "⌥⌘←")
check("T6", Shortcut.fromAXMenu(char: nil, glyph: nil, virtualKey: nil, axModifiers: 0) == nil)

// T7-T8: names
check("T7", Shortcut([.control, .option, .shift, .command], "S").description == "⌃⌥⇧⌘S")
check("T8", [45, 123, 51, 49].map(KeyNames.name) == ["N", "←", "⌫", "Space"])

// T9-T11: menu clicks
do {
    let j = judge([.menuClick: .block])
    let o = j.judge(newWindow, at: t0)
    check("T9", o.verdict.drops && o.verdict.lesson?.headline == "⇧⌘N" && o.action == .closeMenu
          && o.records.first?.kind == .slow && j.score.slow == 1, "\(o)")

    // T12: obeyed inside the window
    let o2 = j.judge(key(45, [.shift, .command]), at: t0 + 3)
    check("T12", o2.records.first?.kind == .obeyed && j.score.obeyed == 1 && o2.action == .obeyed, "\(o2)")
}
do {
    let j = judge([.menuClick: .hint])
    let o = j.judge(newWindow, at: t0)
    check("T10", { if case .hint = o.verdict { return o.action == .none } else { return false } }(), "\(o)")
}
do {
    let j = judge([.menuClick: .block])
    let o = j.judge(.click(.menuItem(title: "About", shortcut: nil)), at: t0)
    check("T11", o.verdict == .allow && o.records.isEmpty)
}

// T13: too late to count as obeyed
do {
    let j = judge([.menuClick: .block])
    _ = j.judge(newWindow, at: t0)
    let o = j.judge(key(45, [.shift, .command]), at: t0 + 11)
    check("T13", o.records.isEmpty && j.score.obeyed == 0)
}

// T14-T19: arrow spam
func presses(_ j: Judge, _ n: Int, _ code: Int = KeyNames.left, _ mods: Mods = [], from t: Double, gap: Double = 0.1) -> [Outcome] {
    (0..<n).map { j.judge(key(code, mods), at: t + Double($0) * gap) }
}
do {
    let j = judge()
    check("T14", presses(j, 4, from: t0).allSatisfy { $0.verdict == .allow })
}
do {
    let j = judge()
    let o = presses(j, 6, from: t0)
    let fifthIsHint: Bool = { if case .hint = o[4].verdict { return true } else { return false } }()
    check("T15", fifthIsHint && j.score.slow == 1 && o[5].verdict == .allow && o[5].records.isEmpty)
}
do {
    let j = judge([.arrowSpam: .block])
    let o = presses(j, 7, from: t0)
    check("T16", o[0..<4].allSatisfy { !$0.verdict.drops } && o[4...].allSatisfy { $0.verdict.drops } && j.score.slow == 1)
}
do {
    let j = judge()
    let a = presses(j, 4, from: t0) + presses(j, 4, from: t0 + 0.3 + 0.7)
    check("T17", a.allSatisfy { $0.verdict == .allow })
}
do {
    let j = judge()
    let a = presses(j, 4, from: t0) + [j.judge(key(0), at: t0 + 0.45)] + presses(j, 4, from: t0 + 0.5)
    check("T18", a.allSatisfy { $0.verdict == .allow })
}
do {
    let j = judge()
    check("T19", presses(j, 5, KeyNames.left, opt, from: t0).allSatisfy { $0.verdict == .allow })
}

// T20: delete spam
do {
    let j = judge()
    let o = presses(j, 5, KeyNames.delete, from: t0)
    check("T20", o[4].verdict.lesson?.headline == "⌥⌫")
}

// T21-T22: Dock
do {
    let j = judge()
    check("T21", j.judge(.click(.dockApp(name: "Mail", isRunning: true)), at: t0).verdict.lesson?.headline == "⌘Tab")
    check("T22", j.judge(.click(.dockApp(name: "Mail", isRunning: false)), at: t0 + 1).verdict.lesson?.headline == "⌘Space")
}

// T23: rule off
do {
    let j = judge([.menuClick: .off])
    let o = j.judge(newWindow, at: t0)
    check("T23", o.verdict == .allow && o.records.isEmpty)
}

// T24: panic key pauses and resumes
do {
    let j = judge([.menuClick: .block])
    let p = j.judge(key(1, [.control, .option, .command]), at: t0)
    let whilePaused = j.judge(newWindow, at: t0 + 1)
    let r = j.judge(key(1, [.control, .option, .command]), at: t0 + 2)
    let after = j.judge(newWindow, at: t0 + 3)
    check("T24", p.verdict == .swallow && p.action == .pauseChanged && whilePaused.verdict == .allow
          && r.records.first?.kind == .resumed && after.verdict.drops)
}

// T25: new day resets the score
do {
    let j = judge()
    let midnight = (t0 / 86400).rounded(.up) * 86400
    _ = j.judge(.click(.dockApp(name: "Mail", isRunning: true)), at: midnight - 60)
    _ = j.judge(.click(.dockApp(name: "Mail", isRunning: true)), at: midnight + 60)
    check("T25", j.score.slow == 1)
}

// T26-T27: config and records
do {
    let c = try? JSONDecoder().decode(Config.self, from: Data("{}".utf8))
    check("T26", c == Config.starter)
    let r = Record(t: t0, kind: .slow, rule: .menuClick, mode: .block, shortcut: "⇧⌘N", detail: "New Window")
    let back = try? JSONDecoder().decode(Record.self, from: JSONEncoder().encode(r))
    check("T27", back == r)
}

// T28: circuit breaker
do {
    let j = judge([.menuClick: .block])
    var last = Outcome(.allow)
    for i in 0..<21 { last = j.judge(newWindow, at: t0 + Double(i)) }
    check("T28", j.config.paused && last.action == .pauseChanged && last.records.contains { $0.kind == .breaker })
}

// Extra: exempt app, text override, plain typing never stored
do {
    var c = Config.starter
    c.exemptBundleIds = ["us.zoom.xos"]
    c.texts["menuClick"] = LessonText(headline: nil, detail: "Keys, not clicks")
    let j = Judge(config: c, dayKey: utc)
    check("X1", j.judge(newWindow, at: t0, app: "us.zoom.xos").verdict == .allow)
    check("X2", j.judge(newWindow, at: t0, app: "com.google.Chrome").verdict.lesson?.detail == "Keys, not clicks")
    _ = j.judge(key(0), at: t0 + 1)
    check("X3", j.recent.last == "key")
}

print("\(passed)/\(passed + failed) passed")
exit(failed == 0 ? 0 : 1)
