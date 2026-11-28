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

    public private(set) var lastHit: AXProbe.Hit?
    private var swallowNextMouseUp = false

    public init(judge: Judge,
                probe: @escaping (CGPoint) -> AXProbe.Hit = AXProbe.probe,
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
            if judge.config.paused { return false }      // skip the AX call entirely
            let hit = probe(event.location)
            lastHit = hit
            if hit.pid == ownPid { return false }         // Sensei's own menu always works
            let drop = decide(judge.judge(.click(hit.target), at: clock(), app: hit.bundleId))
            swallowNextMouseUp = drop                     // a dropped down needs its up dropped too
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

    private func decide(_ o: Outcome) -> Bool {
        onOutcome(o)
        return o.verdict.drops
    }
}
