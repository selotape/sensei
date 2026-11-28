import AppKit

// Test helper for SenseiE2E: shows a window, pops up a menu with known shortcuts,
// and appends the title of every item that actually fires to the log file (argv[1]).

let logPath = CommandLine.arguments.dropFirst().first ?? "/tmp/menutarget.log"

final class Fired: NSObject {
    @objc func fire(_ sender: NSMenuItem) {
        let line = Data((sender.title + "\n").utf8)
        if let h = FileHandle(forWritingAtPath: logPath) {
            h.seekToEndOfFile()
            h.write(line)
            h.closeFile()
        } else {
            FileManager.default.createFile(atPath: logPath, contents: line)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let fired = Fired()

    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 480, height: 360),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "MenuTarget"
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)

    func item(_ title: String, _ key: String, _ mods: NSEvent.ModifierFlags) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(Fired.fire(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = fired
        return i
    }
    let left = String(Character(UnicodeScalar(NSLeftArrowFunctionKey)!))
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.addItem(item("New Window", "n", [.command, .shift]))   // expect ⇧⌘N
    menu.addItem(item("Go Back", left, [.command]))              // expect ⌘←
    menu.addItem(item("Find", "f", [.command, .option]))         // expect ⌥⌘F
    menu.addItem(item("Ctrl Thing", "k", [.control]))            // expect ⌃K
    menu.addItem(item("Plain", "", []))                          // expect no shortcut

    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 40, y: 320), in: window.contentView)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }   // never outlive the test
    app.run()
}
