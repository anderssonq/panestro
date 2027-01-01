import AppKit

@_silgen_name("_AXUIElementGetWindow")
nonisolated private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Makes the element number `n` of an app; nil if a macOS update removed the function.
nonisolated private let elementFromToken: (@convention(c) @Sendable (CFData) -> Unmanaged<AXUIElement>?)? = {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
    guard let function = dlsym(everywhere, "_AXUIElementCreateWithRemoteToken") else { return nil }
    return unsafeBitCast(function, to: (@convention(c) @Sendable (CFData) -> Unmanaged<AXUIElement>?).self)
}()

/// Shortcuts to read and write attributes. AXUIElement can be used from any thread.
nonisolated extension AXUIElement {
    func value(_ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &out) == .success ? out : nil
    }

    func string(_ name: String) -> String? { value(name) as? String }
    func bool(_ name: String) -> Bool { (value(name) as? Bool) ?? false }
    var children: [AXUIElement] { (value(kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

    var position: CGPoint? {
        var point = CGPoint.zero
        return read(kAXPositionAttribute, .cgPoint, &point) ? point : nil
    }

    var size: CGSize? {
        var size = CGSize.zero
        return read(kAXSizeAttribute, .cgSize, &size) ? size : nil
    }

    var frame: CGRect? {
        guard let position, let size else { return nil }
        return CGRect(origin: position, size: size)
    }

    func element(_ name: String) -> AXUIElement? {
        guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func read(_ name: String, _ type: AXValueType, _ out: UnsafeMutableRawPointer) -> Bool {
        guard let value = value(name), CFGetTypeID(value) == AXValueGetTypeID() else { return false }
        return AXValueGetValue(value as! AXValue, type, out)
    }

    @discardableResult
    func set(position point: CGPoint) -> AXError {
        var point = point
        return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &point)!)
    }

    @discardableResult
    func set(size: CGSize) -> AXError {
        var size = size
        return AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    }

    func first(identifier: String, depth: Int) -> AXUIElement? {
        if string(kAXIdentifierAttribute) == identifier { return self }
        guard depth > 0 else { return nil }
        for child in children {
            if let hit = child.first(identifier: identifier, depth: depth - 1) { return hit }
        }
        return nil
    }
}

/// A window that Accessibility can move.
struct AXWindow {
    enum Answer {
        case windows([AXWindow])
        case refused
        case late // it did not answer in time
    }

    let id: CGWindowID
    let pid: pid_t
    let element: AXUIElement

    /// The default of macOS is 6 seconds for each call, and it would freeze the grid. For the whole process.
    static func limitWaits(seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    static func all(of pid: pid_t) -> Answer {
        var list: CFTypeRef?
        switch AXUIElementCopyAttributeValue(
            AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list
        ) {
        case .success: return .windows((list as? [AXUIElement] ?? []).compactMap { AXWindow($0, pid: pid) })
        case .noValue: return .windows([])
        case .cannotComplete: return .late
        default: return .refused
        }
    }

    /// Titles of the windows `ids` of an app, also in spaces that are not visible: an app lists only the ones in
    /// view, so this tries its element numbers one by one. Some are never found. It blocks for a moment.
    nonisolated static func titles(of pid: pid_t, _ ids: Set<CGWindowID>) -> [CGWindowID: String] {
        let end = ProcessInfo.processInfo.systemUptime + 0.3
        var out: [CGWindowID: String] = [:], list: CFTypeRef?
        func read(_ element: AXUIElement) {
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(element, &id) == .success, ids.contains(id), out[id] == nil else { return }
            out[id] = element.string(kAXTitleAttribute)
        }
        let answer = AXUIElementCopyAttributeValue(
            AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list
        )
        guard answer != .cannotComplete else { return [:] } // it hangs
        (list as? [AXUIElement] ?? []).forEach(read)
        guard let elementFromToken else { return out }
        var number: UInt64 = 0
        while out.count < ids.count, ProcessInfo.processInfo.systemUptime < end {
            var token = Data()
            withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
            withUnsafeBytes(of: Int32(0x636F_636F)) { token.append(contentsOf: $0) } // "coco"
            withUnsafeBytes(of: number) { token.append(contentsOf: $0) }
            number += 1
            guard let element = elementFromToken(token as CFData)?.takeRetainedValue(),
                  element.string(kAXRoleAttribute) == kAXWindowRole // a button also knows its window
            else { continue }
            read(element)
        }
        return out
    }

    static func focused() -> AXWindow? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let window = AXUIElementCreateApplication(pid).element(kAXFocusedWindowAttribute)
        else { return nil }
        return AXWindow(window, pid: pid)
    }

    init?(_ element: AXUIElement, pid: pid_t) {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        self.id = id
        self.pid = pid
        self.element = element
    }

    var frame: CGRect? { element.frame }
    var isStandard: Bool { element.string(kAXSubroleAttribute) == kAXStandardWindowSubrole }
    var isFullScreen: Bool { element.bool("AXFullScreen") }

    var isResizable: Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    var zoomButton: CGRect? {
        guard let frame = element.element(kAXZoomButtonAttribute)?.frame, frame.width > 0 else { return nil }
        return frame
    }

    func focus() {
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(
            AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue
        )
    }
}
