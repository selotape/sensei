import CoreGraphics
import Foundation
import SenseiCore

/// The hot path between the event tap and the Judge, with no UI.
/// It decodes a CGEvent, asks the prober what a click hit, asks the Judge,
/// and answers "drop this event?". Testable with synthetic CGEvents and a fake prober.
public final class Gate {
    public let judge: Judge
    public var probe: (CGPoint) -> AXProbe.Hit
    public var frontApp: () -> String?
    public var clock: () -> Double
    public let ownPid: pid_t
    /// Called with every Judge outcome, inside the tap callback. Keep it cheap.
    public var onOutcome: (Outcome) -> Void = { _ in }

    public static let clickRules: [RuleID] = [.menuClick, .dockClick, .browserTab]
    public private(set) var lastHit: AXProbe.Hit?
    /// Diagnostics for status.txt (roles only, never titles).
    public private(set) var clicksProbed = 0
    public private(set) var lastProbeMs = 0.0
    private var swallowNextMouseUp = false
    /// Press on a menu-bar title, drag, release on an item: the item never sees a
    /// mouse-down, so the release is judged instead.
    private var downOnMenuBar = false

    public init(judge: Judge,
                probe: @escaping (CGPoint) -> AXProbe.Hit = { AXProbe.probe($0) },
                frontApp: @escaping () -> String? = { nil },
                clock: @escaping () -> Double = { Date().timeIntervalSince1970 },
                ownPid: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.judge = judge
        self.probe = probe
        self.frontApp = frontApp
        self.clock = clock
        self.ownPid = ownPid
    }

    /// True = drop the event.
    public func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .keyDown:
            return decide(judge.judge(EventTap.decodeKey(event), at: clock(), app: frontApp()))

        case .leftMouseDown:
            swallowNextMouseUp = false
            downOnMenuBar = false
            guard let hit = probeIfUseful(event.location) else { return false }
            if hit.pid == ownPid { return false }         // Sensei's own menu always works
            downOnMenuBar = hit.role == "AXMenuBarItem"
            if case .dockApp = hit.target {
                // ⌘/⌥/⌃-click, or the app already in front: a different action, not a slow switch.
                let f = event.flags
                if f.contains(.maskCommand) || f.contains(.maskAlternate) || f.contains(.maskControl) { return false }
                if let b = hit.dockBundleId, b == frontApp() { return false }
            }
            let drop = decide(judge.judge(.click(hit.target), at: clock(), app: hit.bundleId))
            swallowNextMouseUp = drop                     // a dropped down needs its up dropped too
            return drop

        case .leftMouseUp:
            if swallowNextMouseUp {
                swallowNextMouseUp = false
                return true
            }
            guard downOnMenuBar else { return false }
            downOnMenuBar = false
            guard let hit = probeIfUseful(event.location), hit.pid != ownPid,
                  case .menuItem = hit.target else { return false }
            return decide(judge.judge(.click(hit.target), at: clock(), app: hit.bundleId))

        default:
            return false
        }
    }

    /// Skips the AX call (and its cost to every click) whenever it can't matter.
    private func probeIfUseful(_ p: CGPoint) -> AXProbe.Hit? {
        if judge.config.paused { return nil }
        if Gate.clickRules.allSatisfy({ judge.config.mode($0) == .off }) { return nil }
        if let app = frontApp(), judge.config.exemptBundleIds.contains(app) { return nil }
        let start = CFAbsoluteTimeGetCurrent()
        let hit = probe(p)
        lastProbeMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        clicksProbed += 1
        lastHit = hit
        return hit
    }

    private func decide(_ o: Outcome) -> Bool {
        onOutcome(o)
        return o.verdict.drops
    }
}
