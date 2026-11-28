import AppKit
import SenseiCore

/// The menu-bar item: score as the title, and a menu to pause and set rule modes.
@MainActor
final class StatusBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    var config: () -> Config = { .starter }
    var onTogglePause: () -> Void = {}
    var onSetMode: (RuleID, Mode) -> Void = { _, _ in }
    var onOpenFolder: () -> Void = {}
    var onFeedback: () -> Void = {}
    var misses: () -> [String: Int] = { [:] }
    var lastLesson: () -> String? = { nil }
    var onMute: (String) -> Void = { _ in }
    var onStats: () -> Void = {}

    static let ruleNames: [RuleID: String] = [
        .menuClick: "Menu clicks", .dockClick: "Dock clicks", .arrowSpam: "Arrow spam (←→)",
        .deleteSpam: "Delete spam (⌫)", .wordJumpSpam: "Word-jump spam (⌥←→)", .browserTab: "Browser tab clicks",
    ]

    override init() {
        super.init()
        menu.delegate = self
        item.menu = menu
        setTitle("🥋")
    }

    func setTitle(_ s: String) { item.button?.title = s }

    /// ⌃⌥⌘M: the same menu, at the mouse. On a notched Mac with a full menu bar,
    /// macOS hides overflow icons behind the notch, so the icon can't always be clicked.
    func popUpAtMouse() {
        menuNeedsUpdate(menu)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // Rebuilt every time it opens, so it always shows the live config.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let c = config()
        let head = NSMenuItem(title: "Sensei  (⌃⌥⌘M opens this menu)", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        menu.addItem(ClosureItem(c.paused ? "Resume  (⌃⌥⌘S)" : "Pause  (⌃⌥⌘S)") { [weak self] in self?.onTogglePause() })
        menu.addItem(.separator())
        for rule in Rules.order {
            let sub = NSMenu()
            for mode in Mode.allCases {
                let mi = ClosureItem(mode.rawValue.capitalized) { [weak self] in self?.onSetMode(rule, mode) }
                mi.state = c.mode(rule) == mode ? .on : .off
                sub.addItem(mi)
            }
            let parent = NSMenuItem(title: "\(StatusBar.ruleNames[rule] ?? rule.rawValue): \(c.mode(rule).rawValue)", action: nil, keyEquivalent: "")
            parent.submenu = sub
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        let top = misses().sorted { $0.value > $1.value }.prefix(8)
        let most = NSMenuItem(title: "Most missed shortcuts", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        if top.isEmpty { sub.addItem(NSMenuItem(title: "None yet", action: nil, keyEquivalent: "")) }
        for (shortcut, n) in top {
            let mi = NSMenuItem(title: "\(shortcut)   missed \(n)×", action: nil, keyEquivalent: "")
            mi.isEnabled = false
            sub.addItem(mi)
        }
        most.submenu = sub
        menu.addItem(most)
        if let last = lastLesson(), !c.muted.contains(last) {
            menu.addItem(ClosureItem("Mute “\(last)” (stop teaching it)") { [weak self] in self?.onMute(last) })
        }
        if !c.muted.isEmpty {
            let mutedItem = NSMenuItem(title: "Muted", action: nil, keyEquivalent: "")
            let msub = NSMenu()
            for s in c.muted { msub.addItem(ClosureItem("Unmute \(s)") { [weak self] in self?.onMute(s) }) }
            mutedItem.submenu = msub
            menu.addItem(mutedItem)
        }
        menu.addItem(ClosureItem("Stats…") { [weak self] in self?.onStats() })
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Open config and log folder") { [weak self] in self?.onOpenFolder() })
        menu.addItem(ClosureItem("Feedback on last event  (⌃⌥⌘X)") { [weak self] in self?.onFeedback() })
        menu.addItem(ClosureItem("Quit Sensei") { NSApp.terminate(nil) })
    }
}

/// An NSMenuItem that runs a closure. No key equivalents on purpose.
final class ClosureItem: NSMenuItem {
    private let fn: () -> Void

    init(_ title: String, _ fn: @escaping () -> Void) {
        self.fn = fn
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { fn() }
}
