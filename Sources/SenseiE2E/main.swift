import AppKit
import ApplicationServices
import SenseiCore
import SenseiTap

// End-to-end test on a real Mac session (CI runner or Ron's laptop):
//   E1  a real popup menu in another process is visible through AX
//   E2  AXProbe reads each item's shortcut correctly (the KeyNames glyph/modifier tables)
//   E3  with menuClick on Block, a real click on "New Window" is dropped: the action never fires
//   E4  control: with menuClick Off, the same kind of click does fire (so E3 means something)
// Usage: SenseiE2E <path to MenuTarget> <log file>
// Needs Accessibility for this process; prints SKIP and exits 0 without it.

func out(_ s: String) { print(s); fflush(stdout) }
var failures = 0
func expect(_ id: String, _ ok: Bool, _ note: String = "") {
    out("\(ok ? "PASS" : "FAIL") \(id) \(note)")
    if !ok { failures += 1 }
}
func spin(_ secs: Double) { RunLoop.current.run(until: Date().addingTimeInterval(secs)) }

let args = CommandLine.arguments
let helperPath = args.count > 1 ? args[1]
    : URL(fileURLWithPath: args[0]).deletingLastPathComponent().appendingPathComponent("MenuTarget").path
let logPath = args.count > 2 ? args[2] : "/tmp/sensei-e2e.log"
try? FileManager.default.removeItem(atPath: logPath)

guard AXIsProcessTrusted() else {
    out("SKIP: this process has no Accessibility grant")
    exit(0)
}

// MARK: AX helpers

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
}
func frame(_ el: AXUIElement) -> CGRect? {
    guard let p = attr(el, kAXPositionAttribute), let s = attr(el, kAXSizeAttribute) else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &pt)
    AXValueGetValue(s as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}
func menuItems(_ el: AXUIElement, depth: Int = 0, into found: inout [String: CGRect]) {
    if depth > 6 { return }
    if (attr(el, kAXRoleAttribute) as? String) == kAXMenuItemRole,
       let title = attr(el, kAXTitleAttribute) as? String, !title.isEmpty,
       let f = frame(el), f.width > 0 {
        found[title] = f
    }
    for child in (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
        menuItems(child, depth: depth + 1, into: &found)
    }
}
func click(_ p: CGPoint) {
    let src = CGEventSource(stateID: .hidSystemState)
    CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    spin(0.3)
    CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    spin(0.1)
    CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    spin(1.5)
}
func fired() -> String { (try? String(contentsOfFile: logPath, encoding: .utf8)) ?? "" }

// MARK: run

let helper = Process()
helper.executableURL = URL(fileURLWithPath: helperPath)
helper.arguments = [logPath]
do { try helper.run() } catch { out("FAIL could not launch MenuTarget at \(helperPath): \(error)"); exit(1) }
defer { helper.terminate() }

let appEl = AXUIElementCreateApplication(helper.processIdentifier)
var items: [String: CGRect] = [:]
for _ in 0..<30 {
    items = [:]
    menuItems(appEl, into: &items)
    if items.count >= 5 { break }
    spin(0.5)
}
expect("E1 menu visible through AX", items.count >= 5, "found \(items.keys.sorted())")

let expected: [String: String?] = [
    "New Window": "⇧⌘N", "Go Back": "⌘←", "Find": "⌥⌘F", "Ctrl Thing": "⌃K", "Plain": nil,
]
for (title, want) in expected.sorted(by: { $0.key < $1.key }) {
    guard let f = items[title] else { expect("E2 \(title)", false, "item not found"); continue }
    let hit = AXProbe.probe(CGPoint(x: f.midX, y: f.midY))
    var got: String? = nil
    var gotTitle = ""
    if case .menuItem(let t, let s) = hit.target { got = s?.description; gotTitle = t }
    expect("E2 \(title) shortcut", (want == nil || gotTitle == title) && got == want,
           "want \(want ?? "none") got \(got ?? "none") target \(hit.target) role \(hit.role ?? "-")")
}

// E3/E4: a real tap, a real click.
let judge = Judge(config: .starter)
judge.config.modes["menuClick"] = .block
var outcomes: [Outcome] = []
let gate = Gate(judge: judge)
gate.onOutcome = { outcomes.append($0) }
let tap = EventTap { type, event in gate.handle(type, event) }
guard tap.start() else {
    expect("E3 event tap starts", false, "tapCreate returned nil")
    exit(1)
}

if let f = items["New Window"] {
    click(CGPoint(x: f.midX, y: f.midY))
    expect("E3 blocked click does not fire", !fired().contains("New Window"), "log: \(fired().debugDescription)")
    expect("E3 judge blocked it", outcomes.contains { $0.verdict.drops && $0.action == .closeMenu }, "\(outcomes.map { $0.verdict })")
}
judge.config.modes["menuClick"] = .off
if let f = items["Find"] {
    click(CGPoint(x: f.midX, y: f.midY))
    expect("E4 control: allowed click fires", fired().contains("Find"), "log: \(fired().debugDescription)")
}

out(failures == 0 ? "E2E: all passed" : "E2E: \(failures) failed")
exit(failures == 0 ? 0 : 1)
