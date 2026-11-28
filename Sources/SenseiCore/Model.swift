import Foundation

/// What happened, as the Judge sees it.
public enum Input: Equatable {
    case key(code: Int, mods: Mods, isRepeat: Bool)
    case click(Target)
}

/// What a click landed on (filled in by AXProbe on the Mac).
public enum Target: Equatable {
    case menuItem(title: String, shortcut: Shortcut?)
    case dockApp(name: String, isRunning: Bool)
    case browserTab(title: String)
    case other
}

public enum RuleID: String, Codable, CaseIterable {
    case menuClick, dockClick, arrowSpam, deleteSpam, wordJumpSpam, browserTab
}

public enum Mode: String, Codable, CaseIterable { case off, hint, block }

/// What the toast teaches, and which presses count as obeying it.
public struct Lesson: Equatable {
    public var rule: RuleID
    public var headline: String
    public var detail: String
    public var expect: [Shortcut]

    public init(rule: RuleID, headline: String, detail: String, expect: [Shortcut]) {
        self.rule = rule
        self.headline = headline
        self.detail = detail
        self.expect = expect
    }
}

public enum Verdict: Equatable {
    case allow
    case hint(Lesson)
    case block(Lesson)
    case swallow          // drop the event, nothing to teach (Sensei's own keys)

    public var lesson: Lesson? {
        switch self {
        case .allow, .swallow: return nil
        case .hint(let l), .block(let l): return l
        }
    }
    /// A title-free name, safe to store.
    public var kind: String {
        switch self {
        case .allow: return "allow"
        case .swallow: return "swallow"
        case .hint(let l): return "hint \(l.rule.rawValue) \(l.headline)"
        case .block(let l): return "block \(l.rule.rawValue) \(l.headline)"
        }
    }

    /// True when the Mac layer must drop the event.
    public var drops: Bool {
        switch self {
        case .block, .swallow: return true
        case .allow, .hint: return false
        }
    }
}

/// Side effects the Mac layer performs after the verdict.
public enum Action: Equatable {
    case none
    case pauseChanged   // paused flipped (panic key or breaker): refresh UI, save config
    case openMenu       // ⌃⌥⌘M: show Sensei's menu at the mouse (the icon can hide behind the notch)
    case closeMenu      // a menu click was blocked: close the open menu
    case obeyed         // the pending lesson was done the right way: show a ✓
    case feedback       // ⌃⌥⌘X: write the feedback snapshot
}

public struct Outcome: Equatable {
    public var verdict: Verdict
    public var action: Action
    public var records: [Record]

    public init(_ verdict: Verdict, _ action: Action = .none, _ records: [Record] = []) {
        self.verdict = verdict
        self.action = action
        self.records = records
    }
}

/// Optional per-rule text override, editable in config.json.
public struct LessonText: Codable, Equatable {
    public var headline: String?
    public var detail: String?
    public init(headline: String? = nil, detail: String? = nil) {
        self.headline = headline
        self.detail = detail
    }
}

/// Everything tweakable without a rebuild. Hot-reloaded from config.json.
/// Any missing key falls back to the starter value, so `{}` is a valid config.
public struct Config: Codable, Equatable {
    public var paused: Bool
    public var modes: [String: Mode]          // RuleID.rawValue -> Mode
    public var spamThreshold: Int
    public var spamGap: Double                // seconds between presses in a streak
    public var obeyWindow: Double             // seconds to redo it the right way
    public var toastSeconds: Double
    public var texts: [String: LessonText]    // RuleID.rawValue -> override
    public var exemptBundleIds: [String]      // apps where every rule is off
    public var breakerBlocks: Int             // this many blocks...
    public var breakerWindow: Double          // ...within this many seconds pauses Sensei

    public static let starterModes: [RuleID: Mode] = [
        .menuClick: .block, .dockClick: .hint, .arrowSpam: .hint,
        .deleteSpam: .hint, .wordJumpSpam: .off, .browserTab: .off,
    ]

    public static let starter = Config(
        paused: false, modes: [:], spamThreshold: 5, spamGap: 0.6, obeyWindow: 10,
        toastSeconds: 2.5, texts: [:], exemptBundleIds: [], breakerBlocks: 20, breakerWindow: 60)

    public init(paused: Bool, modes: [String: Mode], spamThreshold: Int, spamGap: Double,
                obeyWindow: Double, toastSeconds: Double, texts: [String: LessonText],
                exemptBundleIds: [String], breakerBlocks: Int, breakerWindow: Double) {
        self.paused = paused
        self.modes = modes
        self.spamThreshold = spamThreshold
        self.spamGap = spamGap
        self.obeyWindow = obeyWindow
        self.toastSeconds = toastSeconds
        self.texts = texts
        self.exemptBundleIds = exemptBundleIds
        self.breakerBlocks = breakerBlocks
        self.breakerWindow = breakerWindow
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = Config.starter
        paused = try c.decodeIfPresent(Bool.self, forKey: .paused) ?? s.paused
        modes = try c.decodeIfPresent([String: Mode].self, forKey: .modes) ?? s.modes
        spamThreshold = try c.decodeIfPresent(Int.self, forKey: .spamThreshold) ?? s.spamThreshold
        spamGap = try c.decodeIfPresent(Double.self, forKey: .spamGap) ?? s.spamGap
        obeyWindow = try c.decodeIfPresent(Double.self, forKey: .obeyWindow) ?? s.obeyWindow
        toastSeconds = try c.decodeIfPresent(Double.self, forKey: .toastSeconds) ?? s.toastSeconds
        texts = try c.decodeIfPresent([String: LessonText].self, forKey: .texts) ?? s.texts
        exemptBundleIds = try c.decodeIfPresent([String].self, forKey: .exemptBundleIds) ?? s.exemptBundleIds
        breakerBlocks = try c.decodeIfPresent(Int.self, forKey: .breakerBlocks) ?? s.breakerBlocks
        breakerWindow = try c.decodeIfPresent(Double.self, forKey: .breakerWindow) ?? s.breakerWindow
        clamp()
    }

    /// config.json is a user-writable file: never trust its numbers or text.
    /// Out-of-range values could disable the breaker or block every ⌫, so they're forced into range.
    public mutating func clamp() {
        func c(_ v: Double, _ lo: Double, _ hi: Double, _ dflt: Double) -> Double { v.isFinite ? min(max(v, lo), hi) : dflt }
        let s = Config.starter
        spamThreshold = min(max(spamThreshold, 2), 50)
        spamGap = c(spamGap, 0.05, 2, s.spamGap)
        obeyWindow = c(obeyWindow, 1, 60, s.obeyWindow)
        toastSeconds = c(toastSeconds, 0.5, 10, s.toastSeconds)
        breakerBlocks = min(max(breakerBlocks, 1), 100)
        breakerWindow = c(breakerWindow, 1, 600, s.breakerWindow)
        texts = texts.mapValues { LessonText(headline: $0.headline.map { String($0.prefix(24)) },
                                             detail: $0.detail.map { String($0.prefix(80)) }) }
        exemptBundleIds = Array(exemptBundleIds.prefix(100))
    }

    public func mode(_ rule: RuleID) -> Mode {
        modes[rule.rawValue] ?? Config.starterModes[rule] ?? .off
    }
}

/// One line of log.jsonl. Never holds typed text: only rule ids, shortcut names, UI titles.
public struct Record: Codable, Equatable {
    public enum Kind: String, Codable { case slow, obeyed, paused, resumed, breaker }
    public var t: Double
    public var kind: Kind
    public var rule: RuleID?
    public var mode: Mode?
    public var shortcut: String?
    public var detail: String?

    public init(t: Double, kind: Kind, rule: RuleID? = nil, mode: Mode? = nil,
                shortcut: String? = nil, detail: String? = nil) {
        self.t = t
        self.kind = kind
        self.rule = rule
        self.mode = mode
        self.shortcut = shortcut
        self.detail = detail
    }
}

public struct Score: Equatable {
    public var slow = 0
    public var obeyed = 0
    public init(slow: Int = 0, obeyed: Int = 0) {
        self.slow = slow
        self.obeyed = obeyed
    }
}
