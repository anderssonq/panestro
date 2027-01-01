import CoreGraphics

/// Remembers the place of each window in the grid of each space. A window that is not on screen for a moment,
/// as all of them while the space changes, keeps its place.
public struct Slots<Space: Hashable, Window: Hashable> {
    private var windows: [Space: [Window]] = [:]
    private var lastSeen: [Space: Set<Window>] = [:] // what the last look found in the spaces that are on screen

    public init() {}

    /// In grid order, also those that are not on screen now; nil when nobody looked at the space yet.
    public subscript(space: Space) -> [Window]? { windows[space] }

    /// Takes what is on screen and returns it in grid order: a higher `rank` first, then the known windows in
    /// their order, then the new ones.
    /// `first`: goes before the others of its rank. Nobody asks for it unless the space has just come to the
    /// screen, or one of its windows opened or closed: a click is not enough.
    /// `isThere`: a window that is not on screen is still in the space.
    public mutating func look(
        at space: Space, _ visible: [Window], first: () -> Window?, rank: (Window) -> Int, isThere: (Window) -> Bool
    ) -> [Window] {
        let before = windows[space] ?? [], shown = Set(visible)
        var all = before.filter { shown.contains($0) || isThere($0) } + visible.filter { !before.contains($0) }
        if lastSeen[space] != shown, let first = first(), shown.contains(first), let index = all.firstIndex(of: first) {
            all.insert(all.remove(at: index), at: 0)
        }
        all = byRank(all, rank)
        windows[space] = all
        lastSeen[space] = shown
        return all.filter(shown.contains)
    }

    /// The spaces on screen now. The others are news when they come back.
    public mutating func show(only spaces: Set<Space>) {
        lastSeen = lastSeen.filter { spaces.contains($0.key) }
    }

    /// Each native tab is a window, and only the one in front is on screen: it takes the place of the one before.
    /// `isSame`: a window that left and a new one have the same app and the same frame.
    public mutating func replaceTabs(
        in space: Space, _ visible: [Window], isSame: (_ old: Window, _ new: Window) -> Bool
    ) {
        let shown = Set(visible)
        for new in visible {
            guard let before = windows[space], !before.contains(new),
                  let index = before.firstIndex(where: { !shown.contains($0) && isSame($0, new) })
            else { continue }
            windows[space]?[index] = new
            if lastSeen[space]?.remove(before[index]) != nil { lastSeen[space]?.insert(new) }
        }
    }

    /// A new space, with nothing in it.
    public mutating func add(_ space: Space) { windows[space] = [] }

    /// The window goes to the end of `space`.
    public mutating func move(_ window: Window, to space: Space) {
        remove(window)
        windows[space, default: []].append(window)
    }

    public mutating func remove(_ window: Window) {
        for space in windows.keys { windows[space]?.removeAll { $0 == window } }
    }
}

/// A higher rank first; the same rank keeps its order.
public func byRank<T>(_ items: [T], _ rank: (T) -> Int) -> [T] {
    items.enumerated().sorted {
        let a = rank($0.element), b = rank($1.element)
        return a != b ? a > b : $0.offset < $1.offset
    }.map(\.element)
}

/// The order of windows that are already on screen when nobody knows it, as at the start of the app.
public enum Reading {
    private static let tolerance = 40.0 // points; windows that start this close are in the same row or column

    /// Indexes of `frames`, by rows or by columns: the one whose grid moves the windows less.
    /// `grid`: the rectangles that the windows get in an order, or none when they have no grid.
    public static func order(of frames: [CGRect], rank: (Int) -> Int, grid: ([Int]) -> [CGRect]) -> [Int] {
        let rows = byRank(lines(frames, start: \.minY, along: \.minX), rank)
        let columns = byRank(lines(frames, start: \.minX, along: \.minY), rank)
        func cost(_ order: [Int]) -> Double {
            let rects = grid(order)
            guard rects.count == order.count else { return .infinity }
            return zip(order, rects).reduce(0) { sum, pair in
                let from = frames[pair.0], to = pair.1
                return sum + abs(from.midX - to.midX) + abs(from.midY - to.midY)
            }
        }
        return rows == columns || cost(rows) <= cost(columns) ? rows : columns
    }

    private static func lines(
        _ frames: [CGRect], start: (CGRect) -> CGFloat, along: (CGRect) -> CGFloat
    ) -> [Int] {
        var lines: [(start: Double, items: [Int])] = []
        for i in frames.indices.sorted(by: { (start(frames[$0]), $0) < (start(frames[$1]), $1) }) {
            if let last = lines.last, start(frames[i]) - last.start <= tolerance {
                lines[lines.count - 1].items.append(i)
            } else {
                lines.append((start(frames[i]), [i]))
            }
        }
        return lines.flatMap { $0.items.sorted { (along(frames[$0]), $0) < (along(frames[$1]), $1) } }
    }
}
