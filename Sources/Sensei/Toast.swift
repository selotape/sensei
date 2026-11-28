import AppKit

/// A floating, click-through card near the top of the screen that shows the lesson.
@MainActor
final class Toast {
    private let width: CGFloat = 440, height: CGFloat = 124
    private let panel: NSPanel
    private let headline = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let bar = NSView()
    private var generation = 0

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 18
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        bar.frame = NSRect(x: 0, y: 0, width: 8, height: height)
        bar.wantsLayer = true

        headline.font = .monospacedSystemFont(ofSize: 44, weight: .semibold)
        headline.alignment = .center
        headline.frame = NSRect(x: 16, y: 50, width: width - 32, height: 58)

        detail.font = .systemFont(ofSize: 15)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .center
        detail.lineBreakMode = .byTruncatingTail
        detail.frame = NSRect(x: 16, y: 18, width: width - 32, height: 22)

        [bar, headline, detail].forEach { bg.addSubview($0) }
    }

    func show(headline h: String, detail d: String, color: NSColor, seconds: Double) {
        headline.stringValue = h
        detail.stringValue = d
        bar.layer?.backgroundColor = color.cgColor

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: vf.midX - width / 2, y: vf.maxY - 80 - height))
        }
        panel.orderFrontRegardless()

        generation += 1
        let g = generation   // a newer toast cancels this one's hide
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, self.generation == g else { return }
            self.panel.orderOut(nil)
        }
    }
}
