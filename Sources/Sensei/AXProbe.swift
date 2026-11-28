import AppKit
import ApplicationServices
import SenseiCore

/// Asks the Accessibility API what is under a screen point.
enum AXProbe {
    struct Hit {
        var target: Target = .other
        var pid: pid_t = 0
        var bundleId: String?
        var role: String?
        var subrole: String?
        var title: String?
    }

    static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari"]

    private static let system: AXUIElement = {
        let s = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(s, 0.15)   // never stall the tap on a hung app
        return s
    }()

    /// `point` is in global top-left coordinates, the same space CGEvent.location uses.
    static func probe(_ point: CGPoint) -> Hit {
        var raw: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &raw) == .success,
              var el = raw else { return Hit() }

        var hit = Hit()
        AXUIElementGetPid(el, &hit.pid)
        hit.bundleId = NSRunningApplication(processIdentifier: hit.pid)?.bundleIdentifier
        hit.role = string(el, kAXRoleAttribute)
        hit.subrole = string(el, kAXSubroleAttribute)
        hit.title = string(el, kAXTitleAttribute)

        // The hit is often a child (text, image) of the element we care about: walk up 3 levels.
        for _ in 0...3 {
            let role = string(el, kAXRoleAttribute)
            let sub = string(el, kAXSubroleAttribute)

            if role == kAXMenuItemRole {
                let shortcut = Shortcut.fromAXMenu(
                    char: string(el, kAXMenuItemCmdCharAttribute),
                    glyph: int(el, kAXMenuItemCmdGlyphAttribute),
                    virtualKey: int(el, kAXMenuItemCmdVirtualKeyAttribute),
                    axModifiers: int(el, kAXMenuItemCmdModifiersAttribute) ?? 0)
                hit.target = .menuItem(title: string(el, kAXTitleAttribute) ?? "", shortcut: shortcut)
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
                let parentRole = element(el, kAXParentAttribute).flatMap { string($0, kAXRoleAttribute) }
                if sub == "AXTabButton" || parentRole == kAXTabGroupRole {
                    hit.target = .browserTab(title: string(el, kAXTitleAttribute) ?? "")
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
