import Carbon.HIToolbox
import Foundation
import PanestroCore

/// Global shortcuts: the fixed ones, with ctrl+alt+cmd, and the one that the user can change.
enum Hotkeys {
    private static let changeable: UInt32 = 1
    private static var actions: [UInt32: () -> Void] = [:]
    private static var changeableReference: EventHotKeyRef?
    private static var changeableKeys: Shortcut?

    /// While it is set, it gets the shortcuts and nothing else happens: the keys of the one that can change, or
    /// nil for a fixed one.
    static var intercept: ((Shortcut?) -> Void)?

    /// `key`: a virtual key code, as kVK_ANSI_P.
    static func add(_ key: Int, _ action: @escaping () -> Void) {
        let id = changeable + 1 + UInt32(actions.count)
        _ = register(id, key, controlKey | optionKey | cmdKey, action)
    }

    /// Replaces the one that it set before. False when macOS refuses, as for the keys of a fixed one.
    static func set(_ keys: Shortcut, _ action: @escaping () -> Void) -> Bool {
        guard keys != changeableKeys else { return true }
        if let changeableReference { UnregisterEventHotKey(changeableReference) }
        changeableReference = register(changeable, keys.key, keys.modifiers.carbon, action)
        changeableKeys = changeableReference == nil ? nil : keys
        return changeableReference != nil
    }

    private static func register(
        _ id: UInt32, _ key: Int, _ modifiers: Int, _ action: @escaping () -> Void
    ) -> EventHotKeyRef? {
        if actions.isEmpty { listen() }
        actions[id] = action
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x504E_5354, id: id),
            GetApplicationEventTarget(), 0, &reference
        )
        if status != noErr { NSLog("panestro: macOS refused the shortcut with key \(key) (\(status))") }
        return reference
    }

    private static func press(_ id: UInt32) {
        if let intercept { intercept(id == changeable ? changeableKeys : nil) } else { actions[id]?() }
    }

    private static func listen() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            let key = id.id
            MainActor.assumeIsolated { Hotkeys.press(key) }
            return noErr
        }, 1, &type, nil, nil)
    }
}

private extension Shortcut.Modifiers {
    var carbon: Int {
        let pairs: [(Self, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        return pairs.filter { contains($0.0) }.reduce(0) { $0 | $1.1 }
    }
}
