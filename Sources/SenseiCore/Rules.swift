import Foundation

/// The current run of identical key presses. Any other key, or a click, resets it.
public struct Streak: Equatable {
    public var code = -1
    public var mods = Mods()
    public var lastT = -Double.infinity
    public var count = 0
    public var startT = -Double.infinity
}

/// What a rule decided. `counts` = this is the first fire (record it, score it, teach it).
public struct RuleHit: Equatable {
    public var lesson: Lesson
    public var counts: Bool
}

/// One function per rule. Each returns nil when it has nothing to say.
/// Order matters: the Judge runs them in `Rules.order` and the first hit wins.
public enum Rules {
    public static let order: [RuleID] = [.menuClick, .dockClick, .arrowSpam, .deleteSpam, .wordJumpSpam, .browserTab]

    /// Terminals: the shell owns the line, so ⌥⌫ / ⌘⌫ / ⌘← don't work there.
    /// They get shell (readline) lessons instead.
    public static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty", "co.zeit.hyper", "com.github.wez.wezterm",
    ]

    public static func evaluate(_ rule: RuleID, _ input: Input, streak: Streak, mode: Mode, threshold: Int,
                                deleteThreshold: Int = 9, app: String? = nil) -> RuleHit? {
        let term = app.map { terminals.contains($0) } ?? false
        switch rule {
        case .menuClick: return menuClick(input, mode)
        case .dockClick: return dockClick(input)
        case .browserTab: return browserTab(input)
        case .arrowSpam: return spam(input, streak, mode, threshold, codes: [KeyNames.left, KeyNames.right], mods: [],
                                     lesson: term ? shellLineLesson(.arrowSpam) : arrowLesson)
        case .deleteSpam: return spam(input, streak, mode, deleteThreshold, codes: [KeyNames.delete], mods: [],
                                      lesson: { _ in term ? shellDeleteLesson : deleteLesson })
        case .wordJumpSpam: return spam(input, streak, mode, threshold, codes: [KeyNames.left, KeyNames.right], mods: [.option],
                                        lesson: term ? shellLineLesson(.wordJumpSpam) : wordJumpLesson)
        }
    }

    static let shellDeleteLesson = Lesson(rule: .deleteSpam, headline: "⌃W", detail: "At the prompt: control (⌃) + W removes a word",
                                          expect: [Shortcut(.control, "W")])

    static func shellLineLesson(_ rule: RuleID) -> (Int) -> Lesson {
        { code in
            code == KeyNames.left
                ? Lesson(rule: rule, headline: "⌃A", detail: "At the prompt: control (⌃) + A = line start, E = end",
                         expect: [Shortcut(.control, "A"), Shortcut(.control, "E")])
                : Lesson(rule: rule, headline: "⌃E", detail: "At the prompt: control (⌃) + E = line end, A = start",
                         expect: [Shortcut(.control, "E"), Shortcut(.control, "A")])
        }
    }

    // MARK: Rule 1: a menu item clicked that has a shortcut

    static func menuClick(_ input: Input, _ mode: Mode = .block) -> RuleHit? {
        guard case .click(.menuItem(let title, let shortcut?)) = input else { return nil }
        // Hint: the click already worked, so "press it" would do it twice (⌘W closing a second window).
        let verb = mode == .block ? "press it" : "next time, press this"
        let detail = title.isEmpty ? verb.prefix(1).uppercased() + verb.dropFirst() : "\(title): \(verb)"
        var expect = [shortcut]
        // A menu's "⌘+" is read as ⇧⌘=; apps accept ⌘= too.
        if shortcut.mods.contains(.shift), shortcut.key == "=" {
            expect.append(Shortcut(shortcut.mods.subtracting(.shift), shortcut.key))
        }
        return RuleHit(lesson: Lesson(rule: .menuClick, headline: shortcut.description, detail: detail, expect: expect), counts: true)
    }

    // MARK: Rule 2: a Dock app clicked

    static func dockClick(_ input: Input) -> RuleHit? {
        guard case .click(.dockApp(let name, let running)) = input else { return nil }
        let lesson = running
            ? Lesson(rule: .dockClick, headline: "⌘Tab", detail: "Hold ⌘, tap Tab until \(name)", expect: [Shortcut(.command, "Tab")])
            : Lesson(rule: .dockClick, headline: "⌘Space", detail: "⌘Space, type \(name), press Return", expect: [Shortcut(.command, "Space")])
        return RuleHit(lesson: lesson, counts: true)
    }

    // MARK: Rule 6: a browser tab clicked

    static func browserTab(_ input: Input) -> RuleHit? {
        guard case .click(.browserTab) = input else { return nil }
        var expect = [Shortcut(.control, "Tab"), Shortcut([.control, .shift], "Tab")]
        for n in 1...9 { expect.append(Shortcut(.command, "\(n)")) }
        return RuleHit(lesson: Lesson(rule: .browserTab, headline: "⌘1–9 · ⌃Tab", detail: "Jump by number, or cycle with ⌃Tab", expect: expect), counts: true)
    }

    // MARK: Rules 3, 4, 5: the same key pressed over and over

    /// Fires on the press that reaches `threshold` (counts). In Block mode, later presses
    /// in the same streak are blocked too, but don't count again.
    static func spam(_ input: Input, _ streak: Streak, _ mode: Mode, _ threshold: Int,
                     codes: Set<Int>, mods: Mods, lesson: (Int) -> Lesson) -> RuleHit? {
        guard case .key(let code, let m, _) = input, codes.contains(code), m == mods,
              streak.code == code, streak.count >= threshold else { return nil }
        if streak.count == threshold { return RuleHit(lesson: lesson(code), counts: true) }
        return mode == .block ? RuleHit(lesson: lesson(code), counts: false) : nil
    }

    static func arrowLesson(_ code: Int) -> Lesson {
        code == KeyNames.left
            ? Lesson(rule: .arrowSpam, headline: "⌥←", detail: "Hold option (⌥) + ← to jump a whole word",
                     expect: [Shortcut(.option, "←"), Shortcut(.command, "←")])
            : Lesson(rule: .arrowSpam, headline: "⌥→", detail: "Hold option (⌥) + → to jump a whole word",
                     expect: [Shortcut(.option, "→"), Shortcut(.command, "→")])
    }

    // Only the word shortcut: ⌘⌫ wipes the whole line, which is never what a few ⌫ meant.
    static let deleteLesson = Lesson(rule: .deleteSpam, headline: "⌥⌫", detail: "Hold option (⌥) + delete: removes a whole word",
                                     expect: [Shortcut(.option, "⌫")])

    static func wordJumpLesson(_ code: Int) -> Lesson {
        code == KeyNames.left
            ? Lesson(rule: .wordJumpSpam, headline: "⌘←", detail: "⌘← jumps to the left edge of the line", expect: [Shortcut(.command, "←")])
            : Lesson(rule: .wordJumpSpam, headline: "⌘→", detail: "⌘→ jumps to the right edge of the line", expect: [Shortcut(.command, "→")])
    }
}
