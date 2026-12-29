import AppKit

/// Lights and messages over the windows. They do not take clicks.
enum Overlay {
    enum Side { case left, right }

    /// A soft border that fades out around `rect`.
    static func glow(_ rect: CGRect) {
        let pad = 6.0
        let window = makeWindow(rect.insetBy(dx: -pad, dy: -pad))
        for (width, alpha) in [(10, 0.15), (6, 0.3), (2.5, 0.95)] {
            let border = CAShapeLayer()
            border.path = CGPath(
                roundedRect: CGRect(x: pad, y: pad, width: rect.width, height: rect.height),
                cornerWidth: 12, cornerHeight: 12, transform: nil
            )
            border.fillColor = nil
            border.lineWidth = width
            border.strokeColor = pink(alpha)
            window.contentView?.layer?.addSublayer(border)
        }
        flash(window, seconds: 0.45)
    }

    /// Light on an edge of `area`, with the icon of the app that left through it.
    static func edgeGlow(_ area: CGRect, _ side: Side, icon: NSImage?) {
        let width = 150.0, size = 56.0, right = side == .right
        let window = makeWindow(
            CGRect(x: right ? area.maxX - width : area.minX, y: area.minY, width: width, height: area.height)
        )
        let light = CAGradientLayer()
        light.frame = CGRect(x: 0, y: 0, width: width, height: area.height)
        light.colors = right ? [pink(0), pink(0.65)] : [pink(0.65), pink(0)]
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        let line = CALayer()
        line.frame = CGRect(x: right ? width - 5 : 0, y: 0, width: 5, height: area.height)
        line.backgroundColor = pink(1)
        window.contentView?.layer?.addSublayer(light)
        window.contentView?.layer?.addSublayer(line)
        if let icon {
            let view = NSImageView(image: icon)
            view.frame = CGRect(
                x: right ? width - size - 20 : 20, y: (area.height - size) / 2, width: size, height: size
            )
            window.contentView?.addSubview(view)
        }
        flash(window, seconds: 1.2)
    }

    /// A short message in the middle of the screen in use.
    static func say(_ text: String) {
        guard let screen = NSScreen.main else { return }
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 24, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 56, height: label.frame.height + 32)
        let area = screen.fullArea
        let window = makeWindow(CGRect(
            x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height
        ))
        window.contentView?.layer?.backgroundColor = CGColor(gray: 0, alpha: 0.75)
        window.contentView?.layer?.cornerRadius = 16
        label.setFrameOrigin(CGPoint(x: 28, y: 16))
        window.contentView?.addSubview(label)
        flash(window, seconds: 1.2)
    }

    /// The pink of the logo.
    private static func pink(_ alpha: Double) -> CGColor {
        CGColor(srgbRed: 1, green: 46 / 255, blue: 136 / 255, alpha: alpha)
    }

    /// `area` has y down, as the windows of the grid.
    private static func makeWindow(_ area: CGRect) -> NSWindow {
        let window = NSWindow(
            contentRect: NSScreen.flip(area), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        window.contentView?.wantsLayer = true
        return window
    }

    /// Shows the window, then fades it out. With Reduce Motion it appears and goes with no fade.
    private static func flash(_ window: NSWindow, seconds: Double) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = 0
        window.orderFrontRegardless()
        fade(window, to: 1, seconds: still ? 0 : 0.12)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            fade(window, to: 0, seconds: still ? 0 : 0.5)
            try? await Task.sleep(for: .seconds(still ? 0 : 0.5))
            window.close()
        }
    }

    private static func fade(_ window: NSWindow, to alpha: Double, seconds: Double) {
        guard seconds > 0 else { return window.alphaValue = alpha }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            window.animator().alphaValue = alpha
        }
    }
}
