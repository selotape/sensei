import CoreGraphics
import Foundation
import SenseiCore

/// Sees every key-down and left click in the session before any app does.
/// The handler returns true to drop the event.
public final class EventTap {
    public typealias Handler = (CGEventType, CGEvent) -> Bool

    private var tap: CFMachPort?
    private let handler: Handler
    private var disables: [CFAbsoluteTime] = []
    /// Called when macOS keeps disabling the tap for being slow: we stop instead of
    /// freezing input again and again.
    public var onGiveUp: () -> Void = {}

    public init(handler: @escaping Handler) { self.handler = handler }

    /// Returns false when macOS refuses the tap (no Accessibility / Input Monitoring).
    public func start() -> Bool {
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let me = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,          // active tap: we may drop events
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
                // macOS turns a slow tap off. Turn it straight back on.
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    me.reenable(timedOut: type == .tapDisabledByTimeout)
                    return Unmanaged.passUnretained(event)
                }
                return me.handler(type, event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: me
        ) else { return false }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        // .commonModes so it keeps firing while a menu is open (menu tracking mode).
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Re-enables after a disable, but gives up after 3 timeouts in a minute.
    private func reenable(timedOut: Bool) {
        guard let t = tap else { return }
        if timedOut {
            let now = CFAbsoluteTimeGetCurrent()
            disables = disables.filter { now - $0 < 60 } + [now]
            if disables.count > 3 {
                onGiveUp()
                return   // stays off: input flows untouched
            }
        }
        CGEvent.tapEnable(tap: t, enable: true)
    }

    public static func decodeKey(_ e: CGEvent) -> Input {
        let code = Int(e.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = e.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let f = e.flags
        var mods = Mods()
        // Arrows also carry maskNumericPad / maskSecondaryFn: ignored on purpose.
        if f.contains(.maskControl) { mods.insert(.control) }
        if f.contains(.maskAlternate) { mods.insert(.option) }
        if f.contains(.maskShift) { mods.insert(.shift) }
        if f.contains(.maskCommand) { mods.insert(.command) }
        return .key(code: code, mods: mods, isRepeat: isRepeat)
    }

    /// Closes an open menu after a blocked menu click.
    public static func postEscape() {
        // Private source + cleared flags: a held ⌘ or ⌥ must not turn this into ⌘⎋ or ⌥⎋.
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(KeyNames.escape), keyDown: down)
            e?.flags = []
            e?.post(tap: .cghidEventTap)
        }
    }
}
