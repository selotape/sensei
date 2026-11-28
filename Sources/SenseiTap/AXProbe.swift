import AppKit
import ApplicationServices
import SenseiCore

/// Asks the Accessibility API what is under a screen point.
public enum AXProbe {
    public struct Hit {
        public var target: Target = .other
        public var pid: pid_t = 0
        public var bundleId: String?
        public var role: String?
        public var subrole: String?
        public init(target: Target = .other, pid: pid_t = 0, bundleId: String? = nil) {
            self.target = target
            self.pid = pid
            self.bundleId = bundleId
        }
    }

    public static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari"]

    private static let system: AXUIElement = {
        let s = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(s, 0.15)   // never stall the tap on a hung app
        return s
    }()

    /// Whole-probe budget. The tap blocks all input while we probe, so we stop early.
    public static let budget: Double = 0.05

    /// `point` is in global top-left coordinates, the same space CGEvent.location uses.
    /// Reads only roles and shortcuts. The menu-item and Dock titles feed the toast and
    /// are never stored. `skipPid` (Sensei itself) returns right after the first call.
    public static func probe(_ point: CGPoint, skipPid: pid_t = getpid()) -> Hit {
        let deadline = CFAbsoluteTimeGetCurrent() + budget
        var raw: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &raw) == .success,
              var el = raw else { return Hit() }

        var hit = Hit()
        AXUIElementGetPid(el, &hit.pid)
        if hit.pid == skipPid { return hit }
        hit.bundleId = NSRunningApplication(processIdentifier: hit.pid)?.bundleIdentifier

        // The hit is often a child (text, image) of the element we care about: walk up 3 levels.
        for level in 0..<3 {
            if CFAbsoluteTimeGetCurrent() > deadline { break }
            let role = string(el, kAXRoleAttribute)
            let sub = string(el, kAXSubroleAttribute)
            if level == 0 {
                hit.role = role
                hit.subrole = sub
            }

            if role == kAXMenuItemRole {
                let shortcut = Shortcut.fromAXMenu(
                    char: string(el, kAXMenuItemCmdCharAttribute),
                    glyph: int(el, kAXMenuItemCmdGlyphAttribute),
                    virtualKey: int(el, kAXMenuItemCmdVirtualKeyAttribute),
                    axModifiers: int(el, kAXMenuItemCmdModifiersAttribute) ?? 0)
                // The title feeds the toast (and, for items with no shortcut, an in-memory
                // click count that proposes one). It is never written to disk.
                let title = string(el, kAXTitleAttribute) ?? ""
                hit.target = .menuItem(title: title, shortcut: shortcut)
                return hit
            }
            if role == "AXDockItem" {
                if sub == "AXApplicationDockItem" {
                    let running = (value(el, "AXIsApplicationRunning") as? NSNumber)?.boolValue ?? false
                    hit.target = .dockApp(name: string(el, kAXTitleAttribute) ?? "the app", isRunning: running)
                }
                return hit
            }
            if let b = hit.bundleId, browsers.contains(b), role == kAXRadioButtonRole {
                let parentRole = sub == "AXTabButton" ? nil : element(el, kAXParentAttribute).flatMap { string($0, kAXRoleAttribute) }
                if sub == "AXTabButton" || parentRole == kAXTabGroupRole {
                    hit.target = .browserTab(title: "")   // tab titles are never read
                    return hit
                }
            }
            guard let parent = element(el, kAXParentAttribute) else { break }
            el = parent
        }
        return hit
    }

    // MARK: attribute helpers

    private static func value(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    private static func string(_ el: AXUIElement, _ name: String) -> String? {
        value(el, name) as? String
    }

    private static func int(_ el: AXUIElement, _ name: String) -> Int? {
        (value(el, name) as? NSNumber)?.intValue
    }

    private static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = value(el, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
}
