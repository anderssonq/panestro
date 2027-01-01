/// Sizes of the windows of an app, in points.
public struct SizeSpec: Equatable, Sendable {
    /// Smallest comfortable size. When it does not fit, the window goes to another space.
    public var minW, minH: Double
    /// Size from which more room does not help.
    public var idealW, idealH: Double
    /// Share of the free room.
    public var weight: Double

    init(minW: Double, minH: Double, idealW: Double, idealH: Double, weight: Double) {
        self.minW = minW
        self.minH = minH
        self.idealW = idealW
        self.idealH = idealH
        self.weight = weight
    }

    /// With width and height exchanged.
    var turned: SizeSpec { SizeSpec(minW: minH, minH: minW, idealW: idealH, idealH: idealW, weight: weight) }

    static let compact = SizeSpec(minW: 420, minH: 400, idealW: 700, idealH: 800, weight: 0.8)
    static let medium = SizeSpec(minW: 640, minH: 400, idealW: 1100, idealH: 800, weight: 1.2)
    static let wide = SizeSpec(minW: 800, minH: 480, idealW: 1200, idealH: 900, weight: 1.5)
    static let usual = SizeSpec(minW: 560, minH: 400, idealW: 1000, idealH: 900, weight: 1)
}

public enum LayoutMode: String, Sendable { case auto, columns, main }

/// A higher one enters the grid first and leaves it last.
public enum Priority: String, Sendable {
    case low, normal, high

    public var rank: Int {
        switch self {
        case .low: 1
        case .normal: 2
        case .high: 3
        }
    }
}

public struct Animation: Equatable, Sendable {
    public var style = MotionStyle.spring
    public var duration = 0.35
    public var halo = true
}

/// The settings in use. The values here are the defaults; the panel saves its changes apart and they win.
public struct Config: Equatable, Sendable {
    /// The app itself: its panel must never enter the grid.
    public static let ownBundle = "com.andersoftware.panestro"
    /// The sizes that the panel offers.
    static let sizes: [String: SizeSpec] = ["compact": .compact, "medium": .medium, "wide": .wide]

    public var gap = 8.0
    var layout = LayoutMode.auto // the panel can change it for each screen
    public var maxColumns = 3
    public var mainRatio = 0.6 // part of the screen for the first window
    public var animation = Animation()
    public var maxWindows = 6 // per space
    public var maxSpaces = 10 // per screen; no new space is created above this
    public var overflow = true // false: never move windows to other spaces
    public var focusFirst = false // true: the window in use takes the first place of the grid
    public var jump = Shortcut.jump // opens the bar to go to a space or a window
    public var idleSeconds = 1.0 // hands off before moving a window to another space
    public var usual = SizeSpec.usual
    public var apps: [String: SizeSpec] = [
        "com.google.Chrome": .wide,
        "com.apple.Safari": .wide,
        "md.obsidian": .wide,
        "com.anthropic.claudefordesktop": .wide,
        "com.microsoft.VSCode": .wide,
        "com.apple.Preview": .wide,
        "dev.herdr.app": .medium,
        "com.apple.Terminal": .medium,
        "net.whatsapp.WhatsApp": .compact,
        "com.apple.Notes": .compact,
    ]
    /// true: never moved or resized.
    public var ignore: [String: Bool] = [
        "com.apple.systempreferences": true,
        "com.apple.calculator": true,
        "com.apple.QuickTimePlayerX": true,
        "org.hammerspoon.Hammerspoon": true,
        ownBundle: true,
    ]
    var screens: [String: LayoutMode] = [:]
    public var priorities: [String: Priority] = [:]

    public init() {}

    public func priority(of bundle: String) -> Priority { priorities[bundle] ?? .normal }
    public func ignores(_ bundle: String) -> Bool { ignore[bundle] ?? false }

    public func layoutOptions(screen uuid: String) -> LayoutOptions {
        LayoutOptions(mode: screens[uuid] ?? layout, maxColumns: maxColumns, mainRatio: mainRatio)
    }
}
