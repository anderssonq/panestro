import AppKit

/// The About window: the logo, the version, why it exists and the links of its author.
final class AboutPanel: NSObject {
    private static let website = URL(string: "https://andersoftware.com")!
    private static let github = URL(string: "https://github.com/anderssonq")!

    private lazy var window = makeWindow()

    func open() {
        if !window.isVisible, let area = NSScreen.main?.visibleFrame { // center() stays on the screen it had
            let size = window.frame.size
            window.setFrameOrigin(CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let logo = NSImageView(image: NSApp.applicationIconImage)
        logo.setAccessibilityElement(false) // the name is next to it
        logo.widthAnchor.constraint(equalToConstant: 128).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 128).isActive = true

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let buttons = NSStackView(views: [
            button("Website", #selector(openWebsite), Self.website),
            button("GitHub", #selector(openGitHub), Self.github),
        ])
        buttons.spacing = 10

        let content = NSStackView(views: [
            logo,
            text("Panestro", size: 30, weight: .black, .white),
            stripes(),
            text("Version \(version)", size: 12, weight: .regular, .lightGray),
            text("Made with love, punk rock\nand pure laziness.", size: 15, weight: .semibold, .white),
            buttons,
            text("© 2026 Andersson Quintero · MIT license", size: 11, weight: .regular, .lightGray),
        ])
        content.orientation = .vertical
        content.spacing = 12
        content.setCustomSpacing(20, after: content.views[4])
        content.setCustomSpacing(18, after: buttons)
        content.edgeInsets = NSEdgeInsets(top: 36, left: 0, bottom: 24, right: 0)
        content.widthAnchor.constraint(equalToConstant: 340).isActive = true

        let window = EscapableWindow(
            contentRect: CGRect(origin: .zero, size: content.fittingSize),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.title = "About Panestro"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .logoInk
        window.contentView = content
        return window
    }

    private func text(_ string: String, size: Double, weight: NSFont.Weight, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.alignment = .center
        return label
    }

    /// The three colors of the mohawk.
    private func stripes() -> NSView {
        let bars = [NSColor.logoPink, .logoYellow, .logoCyan].map { color in
            let bar = NSBox()
            bar.boxType = .custom
            bar.borderWidth = 0
            bar.fillColor = color
            bar.widthAnchor.constraint(equalToConstant: 34).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 4).isActive = true
            return bar
        }
        let row = NSStackView(views: bars)
        row.spacing = 0
        return row
    }

    private func button(_ title: String, _ action: Selector, _ url: URL) -> NSButton {
        let button = PinkButton(title: title, target: self, action: action)
        button.isBordered = false // macOS darkens the color of a bezel, and the text gets hard to read
        button.widthAnchor.constraint(equalToConstant: 104).isActive = true
        button.heightAnchor.constraint(equalToConstant: 32).isActive = true
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.logoInk, .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        ])
        button.toolTip = url.absoluteString
        return button
    }

    @objc private func openWebsite() { NSWorkspace.shared.open(Self.website) }
    @objc private func openGitHub() { NSWorkspace.shared.open(Self.github) }
}

private final class EscapableWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { close() }
}

/// Pink, and yellow while it is pressed, like the sliders of the settings.
private final class PinkButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        (isHighlighted ? NSColor.logoYellow : .logoPink).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        super.draw(dirtyRect)
    }
}
