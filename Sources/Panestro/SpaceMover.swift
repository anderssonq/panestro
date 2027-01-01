import AppKit
import PanestroCore

@_silgen_name("CoreDockSendNotification")
private func CoreDockSendNotification(_ name: CFString, _ unknown: Int32) -> OSStatus

/// Moves windows between spaces and creates spaces on macOS 27, where the direct ways have no effect:
/// a window is carried by its title bar while the space changes with ctrl+arrow, and a new space comes
/// from the button of Mission Control, whose controls are in WindowManager.
///
/// After a cancel no line runs: every wait and every start throws. Whoever cancels must also call `letGo`.
final class SpaceMover {
    enum Result { case moved, failed, user }

    private static let step = 0.9 // seconds for the space animation
    private static let quickStep = 0.08 // macOS counts the presses, so with empty hands nobody has to wait
    private var holding = false // the left button is down because of a carry
    private var openedMissionControl = false

    /// Hands off the keyboard and the mouse for `seconds`.
    static func handsOff(_ seconds: Double) -> Bool {
        idleTime >= seconds && NSEvent.pressedMouseButtons == 0
    }

    static var idleTime: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Carries `window` to `target` and stays there. `.user`: someone touched the keyboard or the mouse
    /// before it started.
    func carry(_ window: AXWindow, on screen: NSScreen, to target: UInt64, idle: Double) async throws -> Result {
        try Task.checkCancellation()
        guard Self.handsOff(idle) else { return .user }
        let pointer = Self.pointer
        window.focus()
        try await pause(0.3)
        guard Self.handsOff(0.3) else { return .user }
        guard let zoom = window.zoomButton, AXWindow.focused()?.id == window.id else { return .failed }
        // Just right of the green button: draggable in every app, and never a browser tab.
        let start = CGPoint(x: zoom.maxX + 4, y: zoom.midY), end = CGPoint(x: start.x + 4, y: start.y + 2)
        Self.movePointer(to: start)
        holding = true
        Self.mouse(.leftMouseDown, at: start)
        try await pause(0.15)
        Self.mouse(.leftMouseDragged, at: end)
        try await pause(0.15)
        try await walk(screen, to: target)
        release(at: end)
        try await pause(0.3)
        Self.movePointer(to: pointer)
        return Spaces.containing(window: window.id).contains(target) ? .moved : .failed
    }

    /// Shows `target` on `screen`, then puts the pointer back. `quickly`: without a stop in each space.
    func show(_ target: UInt64, on screen: NSScreen, quickly: Bool = false) async throws {
        try Task.checkCancellation()
        let pointer = Self.pointer, area = screen.fullArea
        Self.movePointer(to: CGPoint(x: area.midX, y: area.midY))
        defer { Self.movePointer(to: pointer) }
        try await walk(screen, to: target, step: quickly ? Self.quickStep : Self.step)
    }

    /// Adds a space at the end of `screen`; nil when it was not created.
    func addSpace(on screen: NSScreen) async throws -> UInt64? {
        try Task.checkCancellation()
        let before = Set(Spaces.display(screen.uuid)?.all.map(\.id) ?? [])
        if !Self.missionControl(screen.displayID).isOpen { Self.toggleMissionControl() }
        openedMissionControl = true
        var created: UInt64?, pressed = false
        try await pause(0.5)
        for _ in 0..<20 where created == nil {
            if !pressed {
                if let button = Self.missionControl(screen.displayID).display?
                    .first(identifier: "mc.spaces.add", depth: 4) {
                    AXUIElementPerformAction(button, kAXPressAction as CFString)
                    pressed = true
                }
            } else {
                created = Spaces.display(screen.uuid)?.all.first { !before.contains($0.id) }?.id
            }
            if created == nil { try await pause(0.15) }
        }
        closeMissionControl()
        try await pause(0.9)
        return created
    }

    /// Leaves the mouse and Mission Control as the user expects, after a cancel or, with `isEnd`, at the end of
    /// the app.
    func letGo(isEnd: Bool = false) {
        release(at: Self.pointer)
        guard openedMissionControl else { return }
        if isEnd { // it may still be opening, and nothing runs later
            for _ in 0..<20 where !Self.missionControl(0).isOpen { Thread.sleep(forTimeInterval: 0.05) }
            return closeMissionControl()
        }
        closeMissionControl()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { // it may still have been opening
            if !self.openedMissionControl, Self.missionControl(0).isOpen { Self.toggleMissionControl() }
        }
    }

    /// Presses ctrl+arrow until `screen` shows `target`. The pointer must be on that screen.
    private func walk(_ screen: NSScreen, to target: UInt64, step: Double = step) async throws {
        guard let display = Spaces.display(screen.uuid),
              let from = display.all.firstIndex(where: { $0.id == display.active }),
              let to = display.all.firstIndex(where: { $0.id == target })
        else { return }
        for _ in 0..<abs(to - from) {
            Self.pressArrow(right: to > from)
            try await pause(step)
        }
        // macOS can take longer than the animation to report the new space, and callers ask for it at once.
        for _ in 0..<40 where Spaces.display(screen.uuid)?.active != target { try await pause(0.05) }
    }

    private func release(at point: CGPoint) {
        guard holding else { return }
        holding = false
        Self.mouse(.leftMouseUp, at: point)
    }

    private func closeMissionControl() {
        openedMissionControl = false
        if Self.missionControl(0).isOpen { Self.toggleMissionControl() }
    }

    private static func toggleMissionControl() {
        _ = CoreDockSendNotification("com.apple.expose.awake" as CFString, 0)
    }

    private static func missionControl(_ id: CGDirectDisplayID) -> (display: AXUIElement?, isOpen: Bool) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
        else { return (nil, false) }
        let displays = AXUIElementCreateApplication(app.processIdentifier).children
            .filter { $0.string(kAXIdentifierAttribute) == "mc.display" }
        let own = displays.first { ($0.value("AXDisplayID") as? NSNumber)?.uint32Value == id }
        return (own, !displays.isEmpty)
    }

    private static var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    private static func movePointer(to point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1) // without this the mouse is dead for a moment
    }

    private static func mouse(_ type: CGEventType, at point: CGPoint) {
        let event = CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left
        )
        event?.flags = [] // it would take the ctrl of the last arrow, and ctrl+click does not drag
        event?.post(tap: .cghidEventTap)
    }

    private static func pressArrow(right: Bool) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: right ? 124 : 123, keyDown: down)
            event?.flags = down ? [.maskControl, .maskSecondaryFn] : [] // or macOS believes that ctrl stays down
            event?.post(tap: .cghidEventTap)
        }
    }
}
