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
        if let p = pending, let s = pressed {
            if t > p.deadline {
                pending = nil
            } else if p.lesson.expect.contains(s) {
                score.obeyed += 1
                records.append(Record(t: t, kind: .obeyed, rule: p.lesson.rule, shortcut: s.description))
                pending = nil
                action = .obeyed
            }
        }

        // 5. Track the streak of identical presses.
        if case .key(let code, let mods, _) = input {
            if code == streak.code && mods == streak.mods && t - streak.lastT <= config.spamGap {
                streak.count += 1
            } else {
                streak = Streak(code: code, mods: mods, lastT: t, count: 1)
            }
            streak.lastT = t
        } else {
            streak = Streak()
        }

        // 6. Rules, in order. First hit wins.
        for rule in Rules.order {
            let mode = config.mode(rule)
            if mode == .off { continue }
            guard let hit = Rules.evaluate(rule, input, streak: streak, mode: mode, threshold: config.spamThreshold, app: app) else { continue }
            let lesson = applyText(hit.lesson)
            let verdict: Verdict = mode == .block ? .block(lesson) : .hint(lesson)
            if !hit.counts {
                return Outcome(verdict, action, records)   // a later press in a blocked streak
            }
            score.slow += 1
            records.append(Record(t: t, kind: .slow, rule: rule, mode: mode, shortcut: lesson.headline))   // no titles on disk
            if !lesson.expect.isEmpty { pending = (lesson, t + config.obeyWindow) }
            if mode == .block {
                action = rule == .menuClick ? .closeMenu : action
                // 7. Circuit breaker: too many blocks, too fast = probably a bug. Stand down.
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
