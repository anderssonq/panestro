import AppKit
import PanestroCore

/// The bar to go to a space or a window by its name. It takes the keyboard but never makes Panestro the app in
/// front, so closing it gives the keyboard back.
final class JumpPanel: NSObject {
    private static let width = 600.0
    private static let fieldHeight = 64.0
    private static let rowHeight = 44.0
    private static let maxRows = 8
    private static let margin = 12.0 // around the list
    private static let settle = 1.0 // seconds without a change of space; macOS goes on after the last press of a move
    private static let hint = "Go to a desktop or a window"

    private let controller: GridController
    private let field = NSTextField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let empty = NSTextField(labelWithString: "No matches")
    private lazy var window = makeWindow()
    private var screen: NSScreen?
    private var rows: [JumpRow] = []
    private var shown: [JumpRow] = []
    private var titles: Task<Void, Never>?
    private var opening: Task<Void, Never>?

    private(set) var isOpen = false
    var isInUse: Bool { isOpen || opening != nil }

    init(_ controller: GridController) {
        self.controller = controller
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(close), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
    }

    func toggle() {
        if isOpen { return close() }
        guard opening == nil else { return }
        guard controller.stopMove() else { return open() }
        opening = Task { // or the change of space would close it, and the next keys would go to another app
            await spacesSettle()
            opening = nil
            open()
        }
    }

    private func spacesSettle() async {
        func visible() -> [UInt64] { Spaces.displays().map(\.active) }
        var last = visible(), quiet = 0.0
        for _ in 0..<30 where quiet < Self.settle {
            try? await pause(0.1)
            let now = visible()
            quiet = now == last ? quiet + 0.1 : 0
            last = now
        }
    }

    private func open() {
        guard let here = NSScreen.main else { return }
        // When the displays share their spaces, macOS gives them all to the first one.
        let screen = Spaces.display(here.uuid) == nil ? NSScreen.screens[0] : here
        self.screen = screen
        rows = JumpList.read(on: screen)
        field.stringValue = ""
        window.contentView = background(around: content)
        let area = here.visibleFrame
        window.setFrameOrigin(CGPoint(
            x: area.midX - Self.width / 2, y: area.maxY - area.height / 4 - window.frame.height
        ))
        search(select: rows.first { $0.isCurrent }?.item.kind)
        isOpen = true
        window.makeKeyAndOrderFront(nil)
        guard window.isKeyWindow else { return close() } // as with a dialog open: nothing would close it later
        window.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = .logoPink
        titles = Task {
            for await found in JumpList.titles(of: rows) {
                guard !Task.isCancelled else { return }
                add(found)
            }
        }
    }

    @objc private func close() {
        guard isOpen else { return }
        isOpen = false // first: to lose the keyboard also closes it
        titles?.cancel()
        window.orderOut(nil)
    }

    @objc private func go() {
        guard let screen, let row = selected else { return }
        close()
        controller.jump(to: row.space, on: screen, window: row.window)
    }

    // MARK: - Search

    private func add(_ titles: [CGWindowID: String]) {
        for index in rows.indices {
            if let id = rows[index].window?.id, let title = titles[id] { rows[index].item.title = title }
        }
        search(select: selected?.item.kind)
    }

    /// Shows the matches, with `kind` selected if it is there and the best one if not.
    private func search(select kind: JumpItem.Kind? = nil) {
        let byKind = Dictionary(uniqueKeysWithValues: rows.map { ($0.item.kind, $0) })
        shown = JumpSearch.results(field.stringValue, rows.map(\.item)).compactMap { byKind[$0.kind] }
        table.reloadData()
        empty.isHidden = !shown.isEmpty
        resize()
        if !shown.isEmpty { select(shown.firstIndex { $0.item.kind == kind } ?? 0) }
    }

    private var selected: JumpRow? { shown.indices.contains(table.selectedRow) ? shown[table.selectedRow] : nil }

    private func select(_ index: Int) {
        table.selectRowIndexes([index], byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    /// The arrows go around. The keyboard stays in the field, so VoiceOver has to hear the row from here.
    private func step(_ by: Int) {
        guard !shown.isEmpty else { return }
        select((table.selectedRow + by + shown.count) % shown.count)
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: JumpCell.description(of: shown[table.selectedRow]),
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    // MARK: - Views

    private lazy var content: NSView = {
        let content = NSView(frame: CGRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight))
        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!)
        glass.symbolConfiguration = .init(pointSize: 20, weight: .medium)
        glass.contentTintColor = .logoPink
        glass.setAccessibilityElement(false)
        glass.frame = CGRect(x: 24, y: (Self.fieldHeight - 28) / 2, width: 28, height: 28)
        field.font = .systemFont(ofSize: 22)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(string: Self.hint, attributes: [
            .foregroundColor: NSColor.white.withAlphaComponent(0.6), .font: NSFont.systemFont(ofSize: 22),
        ])
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel(Self.hint)
        field.frame = CGRect(x: 64, y: (Self.fieldHeight - 28) / 2, width: Self.width - 88, height: 28)
        let top = NSView(frame: content.bounds)
        top.autoresizingMask = [.width, .minYMargin]
        top.addSubview(glass)
        top.addSubview(field)

        table.addTableColumn(NSTableColumn())
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(go)
        table.setAccessibilityLabel("Places")
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        empty.font = .systemFont(ofSize: 15)
        empty.textColor = .white.withAlphaComponent(0.7)
        empty.alignment = .center
        for view in [top, scroll, empty] { content.addSubview(view) }
        return content
    }()

    private func makeWindow() -> NSPanel {
        let window = KeyPanel(
            contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false // macOS draws it with square corners around the glass
        window.hidesOnDeactivate = false
        window.level = .modalPanel
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        window.animationBehavior = .none
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = "Go to"
        window.delegate = self
        return window
    }

    /// Dark glass, or plain ink for who does not want transparency. Made at each open: the user can change it.
    private func background(around content: NSView) -> NSView {
        let radius = Self.fieldHeight / 2, frame = content.frame
        content.removeFromSuperview()
        content.autoresizingMask = [.width, .height]
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            let ink = NSBox(frame: frame)
            ink.boxType = .custom
            ink.fillColor = .logoInk
            ink.borderColor = .white.withAlphaComponent(0.3)
            ink.cornerRadius = radius
            ink.contentViewMargins = .zero
            ink.contentView = content
            return ink
        }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = radius
            glass.tintColor = .logoInk.withAlphaComponent(0.4)
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView(frame: frame)
        blur.material = .hudWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = radius
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        return blur
    }

    /// As tall as its rows; the field stays where it is.
    private func resize() {
        let list = Double(min(max(shown.count, 1), Self.maxRows)) * Self.rowHeight
        let height = Self.fieldHeight + list + Self.margin, old = window.frame
        window.setFrame(CGRect(x: old.minX, y: old.maxY - height, width: Self.width, height: height), display: true)
        scroll.frame = CGRect(x: Self.margin, y: Self.margin, width: Self.width - 2 * Self.margin, height: list)
        table.sizeLastColumnToFit()
        empty.frame = CGRect(x: 0, y: Self.margin + 12, width: Self.width, height: 20)
    }
}

extension JumpPanel: NSTextFieldDelegate, NSWindowDelegate {
    func controlTextDidChange(_ notification: Notification) { search() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown), #selector(NSResponder.insertTab): step(1)
        case #selector(NSResponder.moveUp), #selector(NSResponder.insertBacktab): step(-1)
        case #selector(NSResponder.insertNewline): go()
        case #selector(NSResponder.cancelOperation): close()
        default: return false
        }
        return true
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

extension JumpPanel: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        JumpCell(shown[row])
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PinkRow() }
}

/// Without a title bar a window refuses the keyboard.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class PinkRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.logoPink.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 14, yRadius: 14).fill()
    }
}

/// A space with the icons of its apps, or a window with its app and its space.
private final class JumpCell: NSTableCellView {
    init(_ row: JumpRow) {
        super.init(frame: .zero)
        let item = row.item, name = item.isSpace ? item.space : item.title.isEmpty ? item.app : item.title
        let title = Self.label(name, size: 15, .white)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let icons = row.icons.map(Self.image)
        var left: [NSView] = [title], right: [NSView] = []
        if item.isSpace {
            right = icons
            if row.isCurrent { left.append(Self.label("here", size: 12, .logoCyan)) }
        } else {
            left = icons + left
            if !item.title.isEmpty { left.append(Self.label(item.app, size: 12, .white.withAlphaComponent(0.7))) }
            right = [Self.label(item.space, size: 12, .white.withAlphaComponent(0.7))]
        }
        let stack = NSStackView()
        stack.setViews(left, in: .leading)
        stack.setViews(right, in: .trailing)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        stack.frame = bounds
        stack.autoresizingMask = [.width, .height]
        addSubview(stack)
        setAccessibilityLabel(Self.description(of: row))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func description(of row: JumpRow) -> String {
        let item = row.item
        if item.isSpace { return item.space + (row.isCurrent ? ", here" : "") }
        return [item.title, item.app, item.space].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func label(_ text: String, size: Double, _ color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: .medium)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    private static func image(_ icon: NSImage) -> NSImageView {
        let view = NSImageView(image: icon)
        view.setAccessibilityElement(false)
        view.widthAnchor.constraint(equalToConstant: 24).isActive = true
        view.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return view
    }
}
