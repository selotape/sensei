import Foundation

/// The brain. Every key press and click goes through `judge` before the app sees it.
/// Deterministic: time and the frontmost app are passed in, never read here.
public final class Judge {
    public static let panic = Shortcut([.control, .option, .command], "S")
    public static let feedbackKey = Shortcut([.control, .option, .command], "X")
    public static let menuKey = Shortcut([.control, .option, .command], "M")

    public var config: Config
    public private(set) var score = Score()
    public private(set) var streak = Streak()
    public private(set) var pending: (lesson: Lesson, deadline: Double)?
    /// Last few inputs as plain names (never typed text), for the feedback snapshot.
    public private(set) var recent: [String] = []
    public private(set) var lastVerdict: Verdict = .allow
    /// All-time misses per shortcut ("⇧⌘N": 7), shown on the toast and in the menu.
    public private(set) var misses: [String: Int] = [:]
    /// Per shortcut: misses in a row (escalation) and uses in a row (graduation).
    public private(set) var missStreak: [String: Int] = [:]
    public private(set) var useStreak: [String: Int] = [:]
    /// The last lesson taught, for "Mute this".
    public private(set) var lastLesson: String?
    /// Clicks on menu items that have no shortcut, per app + title. Memory only, never stored.
    private var noShortcutClicks: [String: Int] = [:]
    /// Asked only when a key-spam rule is about to fire: is the keyboard focus in editable text?
    /// Arrows in a video, a list or a spreadsheet are not slow typing. Unknown = false = stay quiet.
    public var focusIsText: () -> Bool = { true }
    private var focusCache: (streakStart: Double, isText: Bool)?
    public static let spamRules: Set<RuleID> = [.arrowSpam, .deleteSpam, .wordJumpSpam]
    public static let proposeAfter = 3
    public static let proposeHeadline = "Give it a shortcut?"

    private var scoreDay: String?
    private var blockTimes: [Double] = []
    private let dayKey: (Double) -> String

    public init(config: Config, dayKey: @escaping (Double) -> String = Judge.localDay) {
        self.config = config
        self.dayKey = dayKey
    }

    public static func localDay(_ t: Double) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: t))
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Rebuilds misses and streaks from the log at launch (records in time order).
    public func seedHistory(_ records: [Record]) {
        for r in records {
            guard let s = r.shortcut else { continue }
            switch r.kind {
            case .slow: noteMiss(s)
            case .obeyed, .used: noteUse(s)
            default: break
            }
        }
    }

    public func isGraduated(_ s: String) -> Bool {
        config.graduateAfter > 0 && (useStreak[s] ?? 0) >= config.graduateAfter
    }

    private func noteMiss(_ s: String) {
        misses[s, default: 0] += 1
        missStreak[s, default: 0] += 1
        useStreak[s] = 0
    }

    /// True when this use just graduated the shortcut.
    @discardableResult
    private func noteUse(_ s: String) -> Bool {
        missStreak[s] = 0
        useStreak[s, default: 0] += 1
        return config.graduateAfter > 0 && useStreak[s] == config.graduateAfter
    }

    /// Seeds today's score from the log at launch.
    public func seed(_ s: Score, at t: Double) {
        score = s
        scoreDay = dayKey(t)
    }

    /// `app` = bundle id of the app the input goes to (frontmost app for keys, clicked app for clicks).
    public func judge(_ input: Input, at t: Double, app: String? = nil) -> Outcome {
        let out = decide(input, at: t, app: app)
        if out.verdict != .swallow {   // Sensei's own keys stay out of the feedback snapshot
            remember(input)
            lastVerdict = out.verdict
        }
        return out
    }

    private func decide(_ input: Input, at t: Double, app: String?) -> Outcome {
        let pressed: Shortcut? = {
            if case .key(let code, let mods, _) = input { return Shortcut(mods, KeyNames.name(code)) }
            return nil
        }()

        // 1. Sensei's own keys work even while paused.
        if pressed == Judge.panic {
            config.paused.toggle()
            blockTimes.removeAll()
            return Outcome(.swallow, .pauseChanged, [Record(t: t, kind: config.paused ? .paused : .resumed)])
        }
        if pressed == Judge.feedbackKey { return Outcome(.swallow, .feedback) }
        if pressed == Judge.menuKey { return Outcome(.swallow, .openMenu) }

        // 2. Paused, or an exempt app: hands off.
        if config.paused { return Outcome(.allow) }
        if let app = app, config.exemptBundleIds.contains(app) {
            streak = Streak()
            return Outcome(.allow)
        }

        // 3. New day, new score.
        let day = dayKey(t)
        if day != scoreDay {
            score = Score()
            scoreDay = day
        }

        // 4. Did he just do the pending lesson the right way?
        var records: [Record] = []
        var action = Action.none
        // One use per run: holding a key (auto-repeat) or tapping it again and again is one use.
        let sameRun: Bool = {
            guard case .key(let code, let mods, let isRepeat) = input else { return false }
            return isRepeat || (code == streak.code && mods == streak.mods && t - streak.lastT <= config.spamGap)
        }()
        if let p = pending, let s = pressed, !sameRun {
            if t > p.deadline {
                pending = nil
            } else if p.lesson.expect.contains(s) {
                score.obeyed += 1
                records.append(Record(t: t, kind: .obeyed, rule: p.lesson.rule, shortcut: s.description))
                missStreak[p.lesson.headline] = 0   // ⌘← obeys a ⌥← lesson too
                pending = nil
                action = noteUse(s.description) ? .graduated(s.description) : .obeyed
            }
        }
        // Any use of a shortcut Sensei has taught counts toward graduating it.
        if action == .none, !sameRun, let s = pressed, misses[s.description] != nil, !isGraduated(s.description) {
            score.obeyed += 1   // keys used today
            records.append(Record(t: t, kind: .used, shortcut: s.description))
            if noteUse(s.description) { action = .graduated(s.description) }
        }

        // 5. Track the streak of identical presses.
        if case .key(let code, let mods, _) = input {
            if code == streak.code && mods == streak.mods && t - streak.lastT <= config.spamGap {
                streak.count += 1
            } else {
                streak = Streak(code: code, mods: mods, lastT: t, count: 1, startT: t)
            }
            streak.lastT = t
        } else {
            streak = Streak()
        }

        // 6. A menu item with no shortcut, clicked again and again: propose making one.
        if case .click(.menuItem(let title, nil)) = input, config.mode(.menuClick) != .off, !title.isEmpty {
            let key = (app ?? "") + "\u{1}" + title
            noShortcutClicks[key, default: 0] += 1
            if noShortcutClicks[key] == Judge.proposeAfter && !config.muted.contains(Judge.proposeHeadline) {
                let short = title.count > 16 ? String(title.prefix(15)) + "…" : title
                let l = Lesson(rule: .menuClick, headline: Judge.proposeHeadline,
                               detail: "“\(short)” has none. Add one: System Settings → Keyboard → Keyboard Shortcuts → App Shortcuts", expect: [])
                return Outcome(.hint(l), action, records)   // a suggestion: never blocks, never scores
            }
            return Outcome(.allow, action, records)
        }

        // 7. Rules, in order. First hit wins.
        for rule in Rules.order {
            let base = config.mode(rule)
            if base == .off { continue }
            guard let hit = Rules.evaluate(rule, input, streak: streak, mode: base, threshold: config.spamThreshold,
                                              deleteThreshold: config.deleteThreshold, app: app) else { continue }
            var lesson = applyText(hit.lesson)
            let h = hit.lesson.key
            // Muted or graduated: you know this one, stay quiet.
            if config.muted.contains(h) || isGraduated(h) { return Outcome(.allow, action, records) }
            var mode = base
            if Judge.spamRules.contains(rule) {
                // Only in editable text; asked once per streak.
                if focusCache?.streakStart != streak.startT {
                    focusCache = (streak.startT, focusIsText())
                }
                if focusCache?.isText != true { continue }
                // In a terminal the shell may be vim or tmux, where ⌃A edits or is a prefix: never block.
                if let app = app, Rules.terminals.contains(app) { mode = .hint }
            }
            // Escalation (menu clicks only): missed too many times in a row, the hint becomes a block.
            let escalated = rule == .menuClick && base == .hint && config.escalateAfter > 0
                && (missStreak[h] ?? 0) >= config.escalateAfter
            if escalated { mode = .block }
            if !hit.counts {   // a later press in a blocked streak
                if mode != .block { continue }
                return Outcome(mode == .block ? .block(lesson) : .hint(lesson), action, records)
            }
            score.slow += 1
            noteMiss(h)
            lastLesson = h
            let n = misses[h] ?? 1
            if escalated { lesson.detail += " · missed \(n)×, now blocked" }
            else if n > 1 { lesson.detail += " · missed \(n)×" }
            let verdict: Verdict = mode == .block ? .block(lesson) : .hint(lesson)
            records.append(Record(t: t, kind: .slow, rule: rule, mode: mode, shortcut: h))   // no titles on disk
            // Block only: after a hint the action already happened, so pressing it now would do it twice.
            if mode == .block && !lesson.expect.isEmpty { pending = (lesson, t + config.obeyWindow) }
            if mode == .block {
                action = rule == .menuClick ? .closeMenu : action
                // 8. Circuit breaker: too many blocks, too fast = probably a bug. Stand down.
                blockTimes.append(t)
                blockTimes.removeAll { t - $0 > config.breakerWindow }
                if blockTimes.count > config.breakerBlocks {
                    config.paused = true
                    blockTimes.removeAll()
                    records.append(Record(t: t, kind: .breaker))
                    return Outcome(.allow, .pauseChanged, records)
                }
            }
            return Outcome(verdict, action, records)
        }
        return Outcome(.allow, action, records)
    }

    private func applyText(_ l: Lesson) -> Lesson {
        guard let o = config.texts[l.rule.rawValue] else { return l }
        var l = l
        if let h = o.headline { l.headline = h }
        if let d = o.detail { l.detail = d }
        return l
    }

    private func remember(_ input: Input) {
        let s: String
        switch input {
        // Only ⌘ shortcuts and navigation keys are named: ⌥/⌃ combos type characters on many layouts.
        case .key(let code, let mods, _):
            let navKeys: Set<Int> = [KeyNames.left, KeyNames.right, KeyNames.up, KeyNames.down, KeyNames.delete]
            s = mods.contains(.command) || navKeys.contains(code) ? Shortcut(mods, KeyNames.name(code)).description : "key"
        // Only the kind of target, never its title.
        case .click(.menuItem(_, let shortcut)): s = "click menuItem \(shortcut?.description ?? "-")"
        case .click(.dockApp): s = "click dockApp"
        case .click(.browserTab): s = "click browserTab"
        case .click(.other): s = "click other"
        }
        recent.append(s)
        if recent.count > 5 { recent.removeFirst() }
    }
}
