import Foundation

/// Keys that work in every app.
public struct Shortcut: Equatable, Sendable {
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// ⌥⌘P
    public static let jump = Shortcut(key: 35, [.option, .command], name: "P")
    private static let space = 49

    public let key: Int // virtual key code: a place on the keyboard
    public let modifiers: Modifiers
    public let name: String // what the keyboard of the user has on that key

    public init(key: Int, _ modifiers: Modifiers, name: String) {
        self.key = key
        self.modifiers = modifiers
        self.name = name
    }

    /// nil when a value is missing or wrong, or when the keys are not allowed.
    init?(_ raw: Any?) {
        guard let raw = raw as? [String: Any], let key = raw["key"] as? Int, (0...127).contains(key),
              let modifiers = raw["modifiers"] as? Int, (0...15).contains(modifiers),
              let name = raw["name"] as? String, (1...8).contains(name.count)
        else { return nil }
        self.init(key: key, Modifiers(rawValue: modifiers), name: name)
        guard isAllowed else { return nil }
    }

    public var json: [String: Any] { ["key": key, "modifiers": modifiers.rawValue, "name": name] }

    /// In the order of the menus of macOS.
    public var text: String {
        let signs: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return signs.filter { modifiers.contains($0.0) }.map(\.1).joined() + name
    }

    /// Every app loses these keys, so they cannot be ones that people type or that apps need, as ⌘C: two of
    /// ⌃ ⌥ ⌘, or ⌃ or ⌥ with the space bar.
    public var isAllowed: Bool {
        let strong = modifiers.subtracting(.shift)
        if key == Self.space, strong == .control || strong == .option { return true }
        return [.control, .option, .command].filter(strong.contains).count >= 2
    }
}
