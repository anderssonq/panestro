import Carbon.HIToolbox
import Foundation

/// Global shortcuts with ctrl+alt+cmd.
enum Hotkeys {
    private static var actions: [UInt32: () -> Void] = [:]

    /// `key`: a virtual key code, as kVK_ANSI_P.
    static func add(_ key: Int, _ action: @escaping () -> Void) {
        if actions.isEmpty { listen() }
        let id = UInt32(actions.count + 1)
        actions[id] = action
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(key), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x504E_5354, id: id),
            GetApplicationEventTarget(), 0, &reference
        )
        if status != noErr { NSLog("panestro: the shortcut with key \(key) is taken (\(status))") }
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
            MainActor.assumeIsolated { Hotkeys.actions[key]?() }
            return noErr
        }, 1, &type, nil, nil)
    }
}
