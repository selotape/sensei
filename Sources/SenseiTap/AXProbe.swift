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
        /// For a Dock app: the app's bundle id, to skip clicks on the app already in front.
        public var dockBundleId: String?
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
                // A greyed-out item does nothing: not a slow-way action.
                if (value(el, kAXEnabledAttribute) as? NSNumber)?.boolValue == false { return hit }
                let char = string(el, kAXMenuItemCmdCharAttribute)
                let glyph = int(el, kAXMenuItemCmdGlyphAttribute)
                let axMods = int(el, kAXMenuItemCmdModifiersAttribute) ?? 0
                let hasKey = !(char ?? "").isEmpty || glyph != nil
                // Bits above ⌃⌥⇧/no-⌘ (e.g. the Globe key) can't be shown right: teach nothing.
                let shortcut = axMods & ~0xF != 0 ? nil : Shortcut.fromAXMenu(
                    char: char, glyph: glyph,
                    virtualKey: int(el, kAXMenuItemCmdVirtualKeyAttribute), axModifiers: axMods)
                // The title feeds the toast and, for items with no shortcut, an in-memory click
                // count that proposes one. Never written to disk. An empty title = never propose:
                // the item has a key Sensei can't teach, opens a submenu, or isn't in the app's
                // menu bar (pop-ups, context menus, status menus can't get App Shortcuts).
                var title = string(el, kAXTitleAttribute) ?? ""
                if shortcut == nil {
                    let hasSubmenu = ((value(el, kAXChildrenAttribute) as? [AnyObject])?.isEmpty == false)
                    if hasKey || hasSubmenu || !inAppMenuBar(el, deadline: deadline) { title = "" }
                }
                hit.target = .menuItem(title: title, shortcut: shortcut)
                return hit
            }
            if role == "AXDockItem" {
                if sub == "AXApplicationDockItem" {
                    let running = (value(el, "AXIsApplicationRunning") as? NSNumber)?.boolValue ?? false
                    hit.target = .dockApp(name: string(el, kAXTitleAttribute) ?? "the app", isRunning: running)
                    if let url = value(el, kAXURLAttribute) as? URL { hit.dockBundleId = Bundle(url: url)?.bundleIdentifier }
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

    /// Is the keyboard focus in editable text? Asked only when a key-spam rule is about to fire.
    public static func focusedIsText() -> Bool {
        let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"]
        guard let el = element(system, kAXFocusedUIElementAttribute), let role = string(el, kAXRoleAttribute) else { return false }
        return textRoles.contains(role)
    }

    /// Walks up from a menu item: true when it hangs off the app's own menu bar.
    private static func inAppMenuBar(_ item: AXUIElement, deadline: Double) -> Bool {
        var el = item
        for _ in 0..<8 {
            if CFAbsoluteTimeGetCurrent() > deadline { return false }
            guard let parent = element(el, kAXParentAttribute) else { return false }
            let role = string(parent, kAXRoleAttribute)
            if role == kAXMenuBarRole { return true }
            if role == kAXApplicationRole { return false }
            el = parent
        }
        return false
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
