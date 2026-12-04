import AppKit
import ApplicationServices
import SenseiCore
import SenseiTap

/// Wires the pieces: EventTap -> (AXProbe) -> Judge -> Toast / StatusBar / Store.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = Store()
    private let toast = Toast()
    private let bar = StatusBar()
    private let judge = Judge(config: .starter)
    private lazy var gate = Gate(judge: judge, frontApp: { [unowned self] in self.frontApp })
    private var tap: EventTap?
    private var frontApp: String?
    private var configError = false
    private var tapStopped = false
    private var breakerTripped = false
    private var tapRunning = false
    private var outcomesSeen = 0
    private var lastOutcome = "none"
    private let launchedAt = Date()

    private var now: Double { Date().timeIntervalSince1970 }

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadOrCreateConfig()
        judge.seed(store.todayScore(now: now), at: now)
        judge.seedHistory(store.allRecords())
        judge.focusIsText = { AXProbe.focusedIsText() }

        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontApp = id }
        }

        bar.config = { [unowned self] in self.judge.config }
        bar.misses = { [unowned self] in self.judge.misses }
        bar.lastLesson = { [unowned self] in self.judge.lastLesson }
        bar.onMute = { [unowned self] s in
            if self.judge.config.muted.contains(s) { self.judge.config.muted.removeAll { $0 == s } }
            else { self.judge.config.muted.append(s) }
            self.store.saveConfig(self.judge.config)
        }
        bar.onStats = { [unowned self] in NSWorkspace.shared.open(self.store.writeStats(self.judge)) }
        bar.onTogglePause = { [unowned self] in
            self.judge.config.paused.toggle()
            self.breakerTripped = false
            self.store.saveConfig(self.judge.config)
            self.refreshTitle()
        }
        bar.onSetMode = { [unowned self] rule, mode in
            self.judge.config.modes[rule.rawValue] = mode
            self.store.saveConfig(self.judge.config)
            self.refreshTitle()
        }
        bar.onOpenFolder = { [unowned self] in NSWorkspace.shared.open(self.store.dir) }
        bar.onFeedback = { [unowned self] in self.writeFeedback() }

        store.watchConfig { [weak self] in self?.reloadConfig() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.writeStatus() }
        }
        waitForPermission()
    }

    // MARK: setup

    private func loadOrCreateConfig() {
        do {
            if let c = try store.loadConfig() {
                judge.config = c
            } else {
                store.saveConfig(.starter)
            }
        } catch {
            // A broken file must never mean "start blocking": start paused and say so.
            store.quarantineConfig()
            var safe = Config.starter
            safe.paused = true
            judge.config = safe
            store.saveConfig(safe)
            configError = true
        }
    }

    private func reloadConfig() {
        do {
            if var c = try store.loadConfig() {
                c.paused = judge.config.paused   // pause is yours: a file edit can't undo it
                judge.config = c
                configError = false
            }
        } catch {
            configError = true   // keep running on the last good config
        }
        refreshTitle()
    }

    private func waitForPermission() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            startTap()
            return
        }
        bar.setTitle("🥋 ⚠︎ access")
        // Say it on screen too: the menu-bar icon can hide behind the notch.
        var ticks = 0
        nagAccess()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() {
                t.invalidate()
                MainActor.assumeIsolated { self?.startTap() }
                return
            }
            ticks += 1
            if ticks % 450 == 0 { MainActor.assumeIsolated { self?.nagAccess() } }   // every 15 min
        }
    }

    private func nagAccess() {
        toast.show(headline: "🥋 ⚠︎", detail: "Sensei is off: allow it in Settings → Privacy → Accessibility",
                   color: .systemOrange, seconds: 8)
    }

    private func startTap() {
        // The tap's run-loop source is on the main run loop, so the callback is on main.
        gate.onOutcome = { [unowned self] o in MainActor.assumeIsolated { self.apply(o) } }
        let t = EventTap { [unowned self] type, event in
            MainActor.assumeIsolated { self.gate.handle(type, event) }
        }
        t.onGiveUp = { [unowned self] in
            MainActor.assumeIsolated {
                self.judge.config.paused = true
                self.tapStopped = true
                self.refreshTitle()
            }
        }
        if t.start() {
            tap = t
            tapRunning = true
            refreshTitle()
        } else {
            bar.setTitle("🥋 ⚠︎ tap")
        }
    }

    // MARK: outcomes (called by the Gate inside the tap callback: keep it fast)

    /// Writes the log right away (background queue); UI work goes after the callback returns.
    private func apply(_ o: Outcome) {
        outcomesSeen += 1
        if o.verdict != .allow { lastOutcome = "\(o.verdict.kind) at \(Date())" }
        if !o.records.isEmpty { store.append(o.records) }
        if o.records.contains(where: { $0.kind == .breaker }) { breakerTripped = true }
        DispatchQueue.main.async { [self] in
            // Long enough to read: at least 2.5 s plus ~0.35 s a word.
            let words = Double((o.verdict.lesson?.detail ?? "").split(separator: " ").count)
            let secs = max(judge.config.toastSeconds, 2.5 + 0.35 * words)
            switch o.verdict {
            case .hint(let l): toast.show(headline: l.headline, detail: l.detail, color: .systemBlue, seconds: max(secs, 5), onMute: muter(l))
            case .block(let l): toast.show(headline: l.headline, detail: l.detail, color: .systemRed, seconds: max(secs, 5), onMute: muter(l))
            case .allow, .swallow: break
            }
            switch o.action {
            case .obeyed:
                if o.verdict.lesson == nil { toast.show(headline: "✓", detail: "That's the way", color: .systemGreen, seconds: 0.8) }
            case .closeMenu:
                EventTap.postEscape()
            case .pauseChanged:
                if !judge.config.paused { breakerTripped = false }
                store.saveConfig(judge.config)
                if breakerTripped {
                    toast.show(headline: "⏸", detail: "Too many blocks in a minute: Sensei paused itself", color: .systemOrange, seconds: 4)
                }
            case .graduated(let s):
                toast.show(headline: "🎓 \(s)", detail: "Graduated: \(judge.config.graduateAfter) in a row. Sensei stops reminding you", color: .systemGreen, seconds: 3)
            case .openMenu:
                bar.popUpAtMouse()
            case .feedback:
                writeFeedback()
            case .none:
                break
            }
            refreshTitle()
        }
    }

    // MARK: UI

    /// The toast's "Don't remind me": mutes this shortcut (undo from the 🥋 menu → Muted).
    private func muter(_ l: Lesson) -> () -> Void {
        { [weak self] in
            guard let self = self else { return }
            if !self.judge.config.muted.contains(l.key) { self.judge.config.muted.append(l.key) }
            self.store.saveConfig(self.judge.config)
            self.toast.show(headline: "🔇", detail: "Won't remind you about \(l.headline). Undo: 🥋 menu → Muted",
                            color: .systemGray, seconds: 3)
        }
    }

    private func writeStatus() {
        let c = judge.config
        let modes = RuleID.allCases.map { "\($0.rawValue)=\(c.mode($0).rawValue)" }.joined(separator: " ")
        store.writeStatus("""
        Sensei status, updated \(Date())
        build: \(Bundle.main.bundlePath)
        launched: \(launchedAt)
        accessibility trusted: \(AXIsProcessTrusted())
        event tap running: \(tapRunning)\(tapStopped ? " (gave up: too slow)" : "")
        paused: \(c.paused)\(breakerTripped ? " (breaker)" : "")
        config error: \(configError)
        modes: \(modes)
        events judged: \(outcomesSeen)
        last hint/block: \(lastOutcome)
        clicks probed: \(gate.clicksProbed), last: \(lastClick())
        score today: obeyed \(judge.score.obeyed), slow \(judge.score.slow)

        """)
    }

    /// Roles only: what the last probed click hit, and how long the AX call took.
    private func lastClick() -> String {
        guard let h = gate.lastHit else { return "none" }
        let kind: String
        switch h.target {
        case .menuItem(_, let sc): kind = "menuItem \(sc?.description ?? "(no shortcut)")"
        case .dockApp: kind = "dockApp"
        case .browserTab: kind = "browserTab"
        case .other: kind = "other"
        }
        return "\(kind) role=\(h.role ?? "-") subrole=\(h.subrole ?? "-") app=\(h.bundleId ?? "-") \(String(format: "%.0f", gate.lastProbeMs))ms"
    }

    private func refreshTitle() {
        if tapStopped {
            bar.setTitle("🥋 ⚠︎ stopped")
        } else if configError {
            bar.setTitle("🥋 ⚠︎ config")
        } else if judge.config.paused {
            bar.setTitle(breakerTripped ? "⏸ breaker" : "⏸ paused")
        } else {
            bar.setTitle("🥋 ✓\(judge.score.obeyed) ✗\(judge.score.slow)")
        }
    }

    /// ⌃⌥⌘X: snapshot of what Sensei just saw, for "fix the last feedback".
    private func writeFeedback() {
        var snap: [String: Any] = [
            "t": now,
            "recent": judge.recent,
            "lastVerdict": judge.lastVerdict.kind,
            "frontApp": frontApp ?? "",
            "paused": judge.config.paused,
            "modes": Dictionary(uniqueKeysWithValues: RuleID.allCases.map { ($0.rawValue, judge.config.mode($0).rawValue) }),
        ]
        if let h = gate.lastHit {
            let kind: String
            switch h.target {
            case .menuItem(_, let sc): kind = "menuItem \(sc?.description ?? "-")"
            case .dockApp: kind = "dockApp"
            case .browserTab: kind = "browserTab"
            case .other: kind = "other"
            }
            // Roles and the app id only: never titles (they can hold email subjects, doc names).
            snap["click"] = ["target": kind, "role": h.role ?? "", "subrole": h.subrole ?? "", "bundleId": h.bundleId ?? ""]
        }
        store.appendFeedback(snap)
        toast.show(headline: "📝", detail: "Feedback saved. Tell the agent: fix the last feedback", color: .systemPurple, seconds: 2)
    }
}
