import Foundation

/// What the panel changed. The input comes from the panel or from disk, so only known fields with valid
/// values are kept.
public struct Settings: Equatable, Sendable {
    struct App: Equatable, Sendable {
        var priority: Priority?
        var size: String?
        var ignore: Bool?
    }

    var gap: Double?
    var maxWindows: Int?
    var maxColumns: Int?
    var mainRatio: Double?
    var overflow: Bool?
    var focusFirst: Bool?
    var jump: Shortcut?
    var style: MotionStyle?
    var duration: Double?
    var halo: Bool?
    var screens: [String: LayoutMode] = [:]
    var apps: [String: App] = [:]

    public init(_ raw: Any?) {
        let raw = raw as? [String: Any] ?? [:]
        let animation = raw["animation"] as? [String: Any] ?? [:]
        gap = Self.number(raw["gap"], 0...40)?.rounded()
        maxWindows = Self.number(raw["maxWindows"], 1...12).map { Int($0.rounded()) }
        maxColumns = Self.number(raw["maxColumns"], 1...6).map { Int($0.rounded()) }
        mainRatio = Self.number(raw["mainRatio"], 0.3...0.8)
        overflow = Self.boolean(raw["overflow"])
        focusFirst = Self.boolean(raw["focusFirst"])
        jump = Shortcut(raw["jump"])
        style = (animation["style"] as? String).flatMap(MotionStyle.init)
        duration = Self.number(animation["duration"], 0.1...1)
        halo = Self.boolean(animation["halo"])
        for (uuid, value) in raw["screens"] as? [String: Any] ?? [:] {
            screens[uuid] = (value as? String).flatMap(LayoutMode.init)
        }
        for (bundle, value) in raw["apps"] as? [String: Any] ?? [:] where bundle != Config.ownBundle {
            guard let value = value as? [String: Any] else { continue }
            let app = App(
                priority: (value["priority"] as? String).flatMap(Priority.init),
                size: (value["size"] as? String).flatMap { Config.sizes[$0] == nil ? nil : $0 },
                ignore: Self.boolean(value["ignore"])
            )
            if app != App() { apps[bundle] = app }
        }
    }

    /// For the disk and for the panel; `Settings(json)` gives the same settings back.
    public var json: [String: Any] {
        let animation: [String: Any?] = ["style": style?.rawValue, "duration": duration, "halo": halo]
        let out: [String: Any?] = [
            "gap": gap, "maxWindows": maxWindows, "maxColumns": maxColumns, "mainRatio": mainRatio,
            "overflow": overflow, "focusFirst": focusFirst, "jump": jump?.json,
            "animation": animation.compactMapValues { $0 },
            "screens": screens.mapValues(\.rawValue),
            "apps": apps.mapValues { app in
                (["priority": app.priority?.rawValue, "size": app.size, "ignore": app.ignore] as [String: Any?])
                    .compactMapValues { $0 }
            },
        ]
        return out.compactMapValues { $0 }
    }

    /// The defaults with these changes on top.
    public func resolve() -> Config {
        let base = Config()
        var out = base
        out.gap = gap ?? base.gap
        out.maxWindows = maxWindows ?? base.maxWindows
        out.maxColumns = maxColumns ?? base.maxColumns
        out.mainRatio = mainRatio ?? base.mainRatio
        out.overflow = overflow ?? base.overflow
        out.focusFirst = focusFirst ?? base.focusFirst
        out.jump = jump ?? base.jump
        out.animation.style = style ?? base.animation.style
        out.animation.duration = duration ?? base.animation.duration
        out.animation.halo = halo ?? base.animation.halo
        out.screens = screens
        for (bundle, app) in apps {
            out.priorities[bundle] = app.priority
            if let size = app.size.flatMap({ Config.sizes[$0] }) { out.apps[bundle] = size }
            if let ignore = app.ignore { out.ignore[bundle] = ignore }
        }
        return out
    }

    private static func isBoolean(_ value: NSNumber) -> Bool { CFGetTypeID(value) == CFBooleanGetTypeID() }

    private static func number(_ value: Any?, _ limits: ClosedRange<Double>) -> Double? {
        guard let value = value as? NSNumber, !isBoolean(value), !value.doubleValue.isNaN else { return nil }
        return min(max(value.doubleValue, limits.lowerBound), limits.upperBound)
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let value = value as? NSNumber, isBoolean(value) else { return nil }
        return value.boolValue
    }
}
