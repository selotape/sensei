import AppKit

/// A floating, click-through card near the top of the screen that shows the lesson.
@MainActor
final class Toast {
    private let width: CGFloat = 440, height: CGFloat = 124
    private let panel: NSPanel
    private let headline = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let bar = NSView()
    private let button = NSButton(title: "Don't remind me", target: nil, action: nil)
    private let close = NSButton(title: "✕", target: nil, action: nil)
    private var onButton: (() -> Void)?
    private var generation = 0
    private let buttonRow: CGFloat = 34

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
        detail.lineBreakMode = .byWordWrapping
        detail.maximumNumberOfLines = 2
        detail.cell?.truncatesLastVisibleLine = true
        detail.frame = NSRect(x: 16, y: 8, width: width - 32, height: 40)

        button.bezelStyle = .rounded
        button.controlSize = .small
        button.target = self
        button.action = #selector(tapped)
        button.frame = NSRect(x: (width - 150) / 2, y: 10, width: 150, height: 24)

        close.isBordered = false
        close.font = .systemFont(ofSize: 15, weight: .semibold)
        close.contentTintColor = .secondaryLabelColor
        close.target = self
        close.action = #selector(dismiss)
        close.toolTip = "Close"

        [bar, headline, detail, button, close].forEach { bg.addSubview($0) }
    }

    @objc private func dismiss() {
        onButton = nil
        panel.orderOut(nil)
    }

    @objc private func tapped() {
        let fn = onButton
        onButton = nil
        panel.orderOut(nil)
        fn?()
    }

    /// `onMute`: shows a "Don't remind me" button. Only then does the card take clicks
    /// (it never takes focus); otherwise clicks go straight through it.
    func show(headline h: String, detail d: String, color: NSColor, seconds: Double, onMute: (() -> Void)? = nil) {
        headline.stringValue = h
        detail.stringValue = d
        bar.layer?.backgroundColor = color.cgColor
        onButton = onMute
        let extra: CGFloat = onMute == nil ? 0 : buttonRow
        let height = self.height + extra
        button.isHidden = onMute == nil
        close.isHidden = onMute == nil
        close.frame = NSRect(x: width - 34, y: height - 32, width: 26, height: 26)
        panel.ignoresMouseEvents = onMute == nil
        panel.setContentSize(NSSize(width: width, height: height))
        panel.contentView?.frame = NSRect(x: 0, y: 0, width: width, height: height)
        bar.frame = NSRect(x: 0, y: 0, width: 8, height: height)
        headline.frame = NSRect(x: 16, y: 50 + extra, width: width - 32, height: 58)
        detail.frame = NSRect(x: 16, y: 8 + extra, width: width - 32, height: 40)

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
