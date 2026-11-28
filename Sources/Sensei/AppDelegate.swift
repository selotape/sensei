import AppKit
import ApplicationServices
import SenseiCore

/// Wires the pieces: EventTap -> (AXProbe) -> Judge -> Toast / StatusBar / Store.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = Store()
    private let toast = Toast()
    private let bar = StatusBar()
    private var judge = Judge(config: .starter)
    private var tap: EventTap?
    private var swallowNextMouseUp = false
    private var frontApp: String?
    private var lastHit: AXProbe.Hit?
    private var configError = false
    private var breakerTripped = false
    private let myPid = ProcessInfo.processInfo.processIdentifier

    private var now: Double { Date().timeIntervalSince1970 }

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadOrCreateConfig()
        judge.seed(store.todayScore(now: now), at: now)

        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.frontApp = id }
        }

        bar.config = { [unowned self] in self.judge.config }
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
            store.quarantineConfig()
            store.saveConfig(.starter)
        }
    }

    private func reloadConfig() {
        do {
            if let c = try store.loadConfig() {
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
        bar.setTitle("Sensei needs Accessibility")
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            if AXIsProcessTrusted() {
                t.invalidate()
                MainActor.assumeIsolated { self?.startTap() }
            }
        }
    }

    private func startTap() {
        // The tap's run-loop source is on the main run loop, so the callback is on main.
        let t = EventTap { [unowned self] type, event in
            MainActor.assumeIsolated { self.handle(type, event) }
        }
        if t.start() {
            tap = t
            refreshTitle()
        } else {
            bar.setTitle("Sensei: tap failed (Input Monitoring?)")
        }
    }

    // MARK: the hot path (runs inside the tap callback: keep it fast)

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .keyDown:
            return apply(judge.judge(EventTap.decodeKey(event), at: now, app: frontApp))

        case .leftMouseDown:
            swallowNextMouseUp = false
            if judge.config.paused { return false }      // skip the AX call entirely
            let hit = AXProbe.probe(event.location)
            lastHit = hit
            if hit.pid == myPid { return false }          // Sensei's own menu always works
            let drop = apply(judge.judge(.click(hit.target), at: now, app: hit.bundleId))
            swallowNextMouseUp = drop
            return drop

        case .leftMouseUp:
            if swallowNextMouseUp {
                swallowNextMouseUp = false
                return true
            }
            return false

        default:
            return false
        }
    }

    /// Writes the log right away (background queue); UI work goes after the callback returns.
    private func apply(_ o: Outcome) -> Bool {
        if !o.records.isEmpty { store.append(o.records) }
        if o.records.contains(where: { $0.kind == .breaker }) { breakerTripped = true }
        DispatchQueue.main.async { [self] in
            let secs = judge.config.toastSeconds
            switch o.verdict {
            case .hint(let l): toast.show(headline: l.headline, detail: l.detail, color: .systemBlue, seconds: secs)
            case .block(let l): toast.show(headline: l.headline, detail: l.detail, color: .systemRed, seconds: secs)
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
            case .feedback:
                writeFeedback()
            case .none:
                break
            }
            refreshTitle()
        }
        return o.verdict.drops
    }

    // MARK: UI

    private func refreshTitle() {
        if configError {
            bar.setTitle("Sensei: config error")
        } else if judge.config.paused {
            bar.setTitle(breakerTripped ? "⏸ breaker" : "⏸ paused")
        } else {
            bar.setTitle("✓\(judge.score.obeyed) ✗\(judge.score.slow)")
        }
    }

    /// ⌃⌥⌘X: snapshot of what Sensei just saw, for "fix the last feedback".
    private func writeFeedback() {
        var snap: [String: Any] = [
            "t": now,
            "recent": judge.recent,
            "lastVerdict": String(describing: judge.lastVerdict),
            "frontApp": frontApp ?? "",
            "paused": judge.config.paused,
            "modes": Dictionary(uniqueKeysWithValues: RuleID.allCases.map { ($0.rawValue, judge.config.mode($0).rawValue) }),
        ]
        if let h = lastHit {
            snap["click"] = [
                "target": String(describing: h.target),
                "role": h.role ?? "", "subrole": h.subrole ?? "", "title": h.title ?? "",
                "bundleId": h.bundleId ?? "",
            ]
        }
        store.appendFeedback(snap)
        toast.show(headline: "📝", detail: "Feedback saved. Tell the agent: fix the last feedback", color: .systemPurple, seconds: 2)
    }
}
