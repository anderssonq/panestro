import CoreGraphics
import Foundation

public enum MotionStyle: String, Sendable {
    case none, smooth, spring, wave
}

/// The curves of the animation.
public enum Motion {
    private static let stagger = 0.06 // seconds between one window and the next in .wave
    private static let damping = 0.72 // below 1 the spring goes a little past the end and comes back

    /// Progress of the movement at `t` (0 to 1). Always 0 at the start and 1 at the end.
    public static func progress(_ style: MotionStyle, _ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        guard style == .spring else { return 1 - pow(1 - t, 3) }
        let w = 9.0 // the spring is still (under 0.2 %) at t = 1
        let wd = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
    }

    /// Seconds that the window number `index` (from 0) waits.
    public static func delay(_ style: MotionStyle, _ index: Int) -> Double {
        style == .wave ? Double(index) * stagger : 0
    }

    /// Seconds until the last of `count` windows stops.
    public static func total(_ style: MotionStyle, duration: Double, count: Int) -> Double {
        style == .none || count == 0 ? 0 : duration + delay(style, count - 1)
    }

    /// Whole points: some apps refuse fractions.
    public static func between(_ from: CGRect, _ to: CGRect, _ p: Double) -> CGRect {
        func mix(_ a: Double, _ b: Double) -> Double { (a + (b - a) * p + 0.5).rounded(.down) }
        return CGRect(
            x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
            width: mix(from.width, to.width), height: mix(from.height, to.height)
        )
    }

    public static func near(_ a: CGRect, _ b: CGRect, _ tolerance: Double) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
