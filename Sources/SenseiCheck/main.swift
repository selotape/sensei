import Foundation
import CoreGraphics
import SenseiCore
import SenseiTap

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
    c.graduateAfter = 0   // tests opt in to graduation and escalation
    c.escalateAfter = 0
    c.deleteThreshold = 5  // older tests use 5 presses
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
check("T29 function-key char", Shortcut.fromAXMenu(char: "\u{F702}", glyph: nil, virtualKey: nil, axModifiers: 0)?.description == "⌘←")
check("T30 unknown private-use char falls back", Shortcut.fromAXMenu(char: "\u{F8FF}", glyph: 0x65, virtualKey: nil, axModifiers: 0)?.description == "⌘→")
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
    check("T13", !o.records.contains { $0.kind == .obeyed } && o.action != .obeyed && o.records.first?.kind == .used)   // a late use is a plain "used"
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
    var expect = Config.starter
    expect.escalateAfter = 0   // missing key = escalation off
    check("T26", c == expect)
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


// G1-G8: the Gate with synthetic CGEvents (no permissions needed) and a fake prober
func keyEvent(_ code: Int, _ flags: CGEventFlags = []) -> CGEvent {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
    e.flags = flags
    return e
}
func mouse(_ type: CGEventType, _ p: CGPoint = CGPoint(x: 100, y: 100)) -> CGEvent {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!
}
func gate(_ modes: [RuleID: Mode] = [:], hit: AXProbe.Hit = AXProbe.Hit(), clockStep: Double = 0.1) -> (Gate, () -> Int, () -> [Outcome]) {
    var probes = 0, outcomes: [Outcome] = [], t = t0
    let g = Gate(judge: judge(modes), probe: { _ in probes += 1; return hit },
                 clock: { t += clockStep; return t }, ownPid: 4242)
    g.onOutcome = { outcomes.append($0) }
    return (g, { probes }, { outcomes })
}
let menuHit = AXProbe.Hit(target: .menuItem(title: "New Window", shortcut: Shortcut([.shift, .command], "N")), pid: 777, bundleId: "com.google.Chrome")
do {
    let (g, _, _) = gate([.arrowSpam: .block])
    let drops = (0..<6).map { _ in g.handle(.keyDown, keyEvent(KeyNames.left)) }
    check("G1", drops == [false, false, false, false, true, true], "\(drops)")
}
do {
    let a = EventTap.decodeKey(keyEvent(KeyNames.left, [.maskAlternate, .maskNumericPad, .maskSecondaryFn]))
    let b = EventTap.decodeKey(keyEvent(KeyNames.left, [.maskNumericPad, .maskSecondaryFn]))
    check("G2", a == .key(code: 123, mods: .option, isRepeat: false) && b == .key(code: 123, mods: [], isRepeat: false), "\(a) \(b)")
}
do {
    let (g, _, outs) = gate([.menuClick: .block], hit: menuHit)
    let down = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    let up = g.handle(.leftMouseUp, mouse(.leftMouseUp))
    let laterUp = g.handle(.leftMouseUp, mouse(.leftMouseUp))
    check("G3", down && up && !laterUp && outs().first?.action == .closeMenu, "\(down) \(up) \(laterUp)")
}
do {
    var own = menuHit
    own.pid = 4242
    let (g, _, outs) = gate([.menuClick: .block], hit: own)
    check("G4", !g.handle(.leftMouseDown, mouse(.leftMouseDown)) && outs().isEmpty)
}
do {
    let (g, probes, _) = gate([.menuClick: .block], hit: menuHit)
    _ = g.handle(.keyDown, keyEvent(1, [.maskControl, .maskAlternate, .maskCommand]))   // panic: pause
    let dropped = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    check("G5", !dropped && probes() == 0 && g.judge.config.paused)
}
do {
    let (g, _, outs) = gate([.menuClick: .hint], hit: menuHit)
    let down = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    let up = g.handle(.leftMouseUp, mouse(.leftMouseUp))
    check("G6", !down && !up && outs().first?.verdict.lesson?.headline == "⇧⌘N")
}
do {
    let (g, _, outs) = gate()
    let dropped = g.handle(.keyDown, keyEvent(7, [.maskControl, .maskAlternate, .maskCommand]))
    check("G7", dropped && outs().first?.action == .feedback)
}
do {
    // Real AX call with no Accessibility grant: must degrade to .other, never crash.
    let hit = AXProbe.probe(CGPoint(x: 10, y: 10))
    check("G8", hit.target == .other || hit.role != nil)
}
do {
    // Drag-select: press on the menu-bar title, release on an item.
    var bar = AXProbe.Hit(pid: 777, bundleId: "com.apple.finder")
    bar.role = "AXMenuBarItem"
    var hits = [bar, menuHit]
    var outs: [Outcome] = []
    let g = Gate(judge: judge([.menuClick: .hint]), probe: { _ in hits.removeFirst() }, ownPid: 4242)
    g.onOutcome = { outs.append($0) }
    let down = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    let up = g.handle(.leftMouseUp, mouse(.leftMouseUp))
    check("G9 drag-select is judged", !down && !up && outs.last?.verdict.lesson?.headline == "⇧⌘N" && g.clicksProbed == 2, "\(outs.map { $0.verdict.kind })")
}
do {
    // A plain click on a menu-bar title (down+up on the title) judges nothing on the up.
    var bar = AXProbe.Hit(pid: 777)
    bar.role = "AXMenuBarItem"
    let (g, _, outs) = gate([.menuClick: .block], hit: bar)
    _ = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    let up = g.handle(.leftMouseUp, mouse(.leftMouseUp))
    check("G10 title click untouched", !up && outs().count == 1)
}
do {
    // Terminals get shell lessons: ⌥⌫ and ⌘⌫ don't work in a shell.
    let j = judge([.deleteSpam: .hint])
    var last = Outcome(.allow)
    for i in 0..<5 { last = j.judge(.key(code: KeyNames.delete, mods: [], isRepeat: false), at: t0 + Double(i) * 0.1, app: "com.apple.Terminal") }
    let ok = j.judge(.key(code: 13, mods: .control, isRepeat: false), at: t0 + 1, app: "com.apple.Terminal")
    check("T31 terminal delete → ⌃W", last.verdict.lesson?.headline == "⌃W" && ok.records.first?.kind == .used, "\(last.verdict.kind)")
    let k = judge([.deleteSpam: .hint])
    for i in 0..<5 { last = k.judge(.key(code: KeyNames.delete, mods: [], isRepeat: false), at: t0 + Double(i) * 0.1, app: "com.apple.TextEdit") }
    check("T32 elsewhere still ⌥⌫", last.verdict.lesson?.headline == "⌥⌫")
}
do {
    let (g, _, outs) = gate()
    let dropped = g.handle(.keyDown, keyEvent(46, [.maskControl, .maskAlternate, .maskCommand]))
    check("G11 ⌃⌥⌘M opens the menu", dropped && outs().first?.action == .openMenu)
}
do {
    // Miss counter, like Key Promoter X: the toast says how often you've missed it.
    let j = judge([.menuClick: .hint])
    let item = Input.click(.menuItem(title: "New Window", shortcut: Shortcut([.shift, .command], "N")))
    let a = j.judge(item, at: t0, app: "com.google.Chrome")
    let b = j.judge(item, at: t0 + 1, app: "com.google.Chrome")
    check("T33 missed n×", a.verdict.lesson?.detail.contains("missed") == false
          && b.verdict.lesson?.detail.hasSuffix("missed 2×") == true && j.misses["⇧⌘N"] == 2
          && b.records.first?.shortcut == "⇧⌘N", "\(b.verdict.kind)")
}
do {
    // A shortcut-less item clicked 3 times: propose one. A hint even in Block mode, no score.
    let j = judge([.menuClick: .block])
    let item = Input.click(.menuItem(title: "Show Sidebar", shortcut: nil))
    let outs = (0..<4).map { j.judge(item, at: t0 + Double($0), app: "com.apple.finder") }
    let third = outs[2].verdict
    check("T34 propose a shortcut", outs[0].verdict == .allow && outs[1].verdict == .allow && !third.drops
          && third.lesson?.headline == "Give it a shortcut?" && outs[3].verdict == .allow
          && j.score.slow == 0 && outs.allSatisfy { $0.records.isEmpty }, "\(third.kind)")
}
let tabDock = Input.click(.dockApp(name: "Chrome", isRunning: true))
do {
    // Mute: a muted shortcut is never taught.
    let j = judge([.dockClick: .hint])
    j.config.muted = ["⌘Tab"]
    check("T35 mute", j.judge(tabDock, at: t0).verdict == .allow && j.score.slow == 0)
}
do {
    // Graduation: N uses in a row retire the lesson; a miss resets the count.
    let j = judge([.dockClick: .hint])
    j.config.graduateAfter = 3
    _ = j.judge(tabDock, at: t0)                                    // taught once
    let tab = key(48, .command)
    let uses = (1...3).map { j.judge(tab, at: t0 + 100 + Double($0), app: "x") }
    let after = j.judge(tabDock, at: t0 + 200)
    check("T36 graduation", uses[2].action == .graduated("⌘Tab") && uses[0].records.first?.kind == .used
          && after.verdict == .allow && j.isGraduated("⌘Tab"), "\(uses.map { $0.action })")
}
do {
    // Escalation: after N misses in a row a hint becomes a block; one use resets it.
    let j = judge([.menuClick: .hint])
    j.config.escalateAfter = 2
    let v = (0..<3).map { j.judge(newWindow, at: t0 + Double($0) * 100).verdict }
    _ = j.judge(key(45, [.shift, .command]), at: t0 + 1000, app: "x")
    let reset = j.judge(newWindow, at: t0 + 2000).verdict
    check("T37 escalation", !v[0].drops && !v[1].drops && v[2].drops
          && v[2].lesson?.detail.contains("now blocked") == true && !reset.drops, "\(v.map { $0.kind })")
}
do {
    // Soft preset (Hadas): escalation stays off, however often she misses.
    let soft = try? JSONDecoder().decode(Config.self, from: Data(contentsOf: URL(fileURLWithPath: "presets/soft.json")))
    let old = try? JSONDecoder().decode(Config.self, from: Data(#"{"modes":{"menuClick":"hint"}}"#.utf8))
    var softBlocks = 0
    if let s = soft {
        let j = Judge(config: s, dayKey: utc)
        for i in 0..<50 { if j.judge(tabDock, at: t0 + Double(i) * 100).verdict.drops { softBlocks += 1 } }
    }
    check("T38 soft never escalates", soft?.escalateAfter == 0 && old?.escalateAfter == 0 && softBlocks == 0, "\(softBlocks)")
}
do {
    // History replay at launch rebuilds misses and streaks.
    let j = judge()
    j.seedHistory([Record(t: 1, kind: .slow, shortcut: "⌘N"), Record(t: 2, kind: .slow, shortcut: "⌘N"),
                   Record(t: 3, kind: .used, shortcut: "⌘N")])
    check("T39 seed history", j.misses["⌘N"] == 2 && j.missStreak["⌘N"] == 0 && j.useStreak["⌘N"] == 1)
}
do {
    // Delete hint: needs 9 presses by default (a few ⌫ is normal typing), and teaches only the word shortcut.
    var c = Config.starter
    c.modes[RuleID.deleteSpam.rawValue] = .hint
    let j = Judge(config: c, dayKey: utc)
    let o = (0..<9).map { j.judge(key(KeyNames.delete), at: t0 + Double($0) * 0.1, app: "com.apple.TextEdit") }
    let l = o[8].verdict.lesson
    check("T40 delete hint at 9, word only", o[0..<8].allSatisfy { $0.verdict == .allow } && l?.headline == "⌥⌫"
          && l?.expect == [Shortcut(.option, "⌫")] && l?.detail.contains("⌘") == false)
}
do {
    // Review fixes. Spam rules stay quiet outside text; escalation is menu-only; one use per run;
    // hint mode never sets a pending "press it now"; mute by key survives a text override.
    let j = judge([.arrowSpam: .hint])
    j.focusIsText = { false }
    let arrows = (0..<6).map { j.judge(key(KeyNames.right), at: t0 + Double($0) * 0.1, app: "com.google.Chrome") }
    check("T41 arrows outside text are quiet", arrows.allSatisfy { $0.verdict == .allow })

    let k = judge([.dockClick: .hint])
    k.config.escalateAfter = 2
    let dock = (0..<4).map { k.judge(tabDock, at: t0 + Double($0) * 100).verdict }
    check("T42 no escalation for Dock", dock.allSatisfy { !$0.drops })

    let g = judge([.dockClick: .hint])
    g.config.graduateAfter = 3
    _ = g.judge(tabDock, at: t0)
    let held = (0..<10).map { g.judge(.key(code: 48, mods: .command, isRepeat: $0 > 0), at: t0 + 50 + Double($0) * 0.05, app: "x") }
    check("T43 holding a key is one use", held.filter { $0.records.contains { $0.kind == .used } }.count == 1 && !g.isGraduated("⌘Tab"))

    let h = judge([.menuClick: .hint])
    let o = h.judge(newWindow, at: t0)
    let after = h.judge(key(45, [.shift, .command]), at: t0 + 2, app: "x")
    check("T44 hint: no 'press it' pending", o.verdict.lesson?.detail.contains("next time") == true
          && h.pending == nil && after.action != .obeyed && after.records.first?.kind == .used)

    let m = judge([.menuClick: .hint])
    m.config.texts["menuClick"] = LessonText(headline: "Keys!", detail: nil)
    let first = m.judge(newWindow, at: t0)
    m.config.muted = [first.verdict.lesson!.key]
    check("T45 mute by key", first.verdict.lesson?.headline == "Keys!" && m.judge(newWindow, at: t0 + 100).verdict == .allow)

    let z = judge([.menuClick: .block])
    let zoom = z.judge(.click(.menuItem(title: "Zoom In", shortcut: Shortcut([.shift, .command], "="))), at: t0)
    check("T46 ⌘= obeys a ⌘+ lesson", zoom.verdict.lesson?.expect.contains(Shortcut(.command, "=")) == true)

    let tm = judge([.deleteSpam: .block])
    let td = (0..<7).map { tm.judge(key(KeyNames.delete), at: t0 + Double($0) * 0.1, app: "com.apple.Terminal") }
    check("T47 terminals never block", td.allSatisfy { !$0.verdict.drops } && td[4].verdict.lesson?.headline == "⌃W")
}

// S1-S5: security-review regressions
do {
    let c = try? JSONDecoder().decode(Config.self, from: Data(#"{"spamThreshold":0,"breakerBlocks":999999,"breakerWindow":-5,"spamGap":1e9,"texts":{"menuClick":{"detail":"\#(String(repeating: "x", count: 500))"}}}"#.utf8))
    check("S1 config clamped", c?.spamThreshold == 2 && c?.breakerBlocks == 100 && c?.breakerWindow == 1
          && c?.spamGap == 2 && c?.texts["menuClick"]?.detail?.count == 80, "\(String(describing: c))")
}
do {
    let j = judge([.menuClick: .block])
    let o = j.judge(.click(.menuItem(title: "Q3 reorg - CONFIDENTIAL", shortcut: Shortcut(.command, "O"))), at: t0)
    check("S2 no titles in log", o.records.allSatisfy { $0.detail == nil })
    check("S3 no titles in recent", !j.recent.joined().contains("CONFIDENTIAL") && !j.lastVerdict.kind.contains("CONFIDENTIAL"))
    _ = j.judge(key(37, opt), at: t0 + 1)   // ⌥L types "@" on some layouts
    check("S4 ⌥ combos not named", j.recent.last == "key")
}
do {
    let (g, probes, _) = gate([.menuClick: .off, .dockClick: .off, .browserTab: .off], hit: menuHit)
    let dropped = g.handle(.leftMouseDown, mouse(.leftMouseDown))
    check("S5 no AX probe when click rules are off", !dropped && probes() == 0)
}

print("\(passed)/\(passed + failed) passed")
exit(failed == 0 ? 0 : 1)
