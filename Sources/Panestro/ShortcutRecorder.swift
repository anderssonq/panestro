import AppKit
import Carbon.HIToolbox
import PanestroCore

/// Waits for the keys that the user wants as a shortcut. Those of macOS, as ⌥⌘Space, never arrive.
final class ShortcutRecorder {
    enum Result {
        case keys(Shortcut)
        case refused(String) // why; it goes on waiting
        case cancelled
    }

    private var monitor: Any?
    private var report: (Result) -> Void = { _ in }

    /// `report` gets the end, and each refusal before it.
    func start(_ report: @escaping (Result) -> Void) {
        stop()
        self.report = report
        // The shortcuts of Panestro never arrive as keys.
        Hotkeys.intercept = { [weak self] keys in
            if let keys { self?.end(.keys(keys)) } else { self?.report(.refused("Panestro already uses those keys")) }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.receive(event)
            return nil
        }
    }

    func cancel() {
        if monitor != nil { end(.cancelled) }
    }

    /// With no report: whoever asks already knows it.
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        Hotkeys.intercept = nil
    }

    private func end(_ result: Result) {
        stop()
        report(result)
    }

    private func receive(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { return end(.cancelled) }
        guard let keys = Shortcut(event) else { return report(.refused("Use a letter, a number, a sign or the space bar")) }
        guard keys.isAllowed else { return report(.refused("Use two of ⌃ ⌥ ⌘, or ⌃ or ⌥ with the space bar")) }
        end(.keys(keys))
    }
}

extension Shortcut.Modifiers {
    private static let pairs: [(own: Self, flag: NSEvent.ModifierFlags)] = [
        (.control, .control), (.option, .option), (.shift, .shift), (.command, .command),
    ]

    init(_ flags: NSEvent.ModifierFlags) { self.init(Self.pairs.filter { flags.contains($0.flag) }.map(\.own)) }
    var flags: NSEvent.ModifierFlags { .init(Self.pairs.filter { contains($0.own) }.map(\.flag)) }
}

private extension Shortcut {
    /// nil for a key with no sign of its own, as an arrow.
    init?(_ event: NSEvent) {
        let modifiers = Modifiers(event.modifierFlags)
        let key = Int(event.keyCode)
        if key == kVK_Space {
            self.init(key: key, modifiers, name: "Space")
            return
        }
        guard let sign = event.characters(byApplyingModifiers: [])?.uppercased(), sign.count == 1,
              let first = sign.first, first.isLetter || first.isNumber || first.isPunctuation || first.isSymbol
        else { return nil }
        self.init(key: key, modifiers, name: sign)
    }
}
