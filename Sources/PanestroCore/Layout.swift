import CoreGraphics

/// What the grid needs to know about one window.
public struct WindowSpec: Equatable, Sendable {
    public var size: SizeSpec
    /// Wants a full-height column of its own.
    public var alone: Bool

    public init(_ size: SizeSpec, alone: Bool = false) {
        self.size = size
        self.alone = alone
    }
}

public struct LayoutOptions: Equatable, Sendable {
    public var mode: LayoutMode
    public var maxColumns: Int? // only for .columns
    public var mainRatio: Double // only for .main
    /// nil also when the windows only fit without the main window or the priority columns.
    public var strict: Bool

    public init(mode: LayoutMode = .auto, maxColumns: Int? = nil, mainRatio: Double = 0.6, strict: Bool = false) {
        self.mode = mode
        self.maxColumns = maxColumns
        self.mainRatio = mainRatio
        self.strict = strict
    }
}

/// The math of the grid.
public enum Layout {
    /// Above this many windows only even grids are tried: all the row splits are 2^(n-1).
    private static let maxSearch = 10

    /// Rectangles for all the specs, in their order; nil if they do not fit.
    public static func arrange(
        _ frame: CGRect, _ specs: [WindowSpec], gap: Double, _ options: LayoutOptions = .init()
    ) -> [CGRect]? {
        guard !specs.isEmpty else { return [] }
        let (rects, plain) = wanted(frame, specs, gap, options)
        if rects != nil || (options.strict && !plain) { return rects }
        if options.mode == .columns { return columns(frame, specs, gap, options.maxColumns, alone: []) }
        return search(frame, specs, gap)
    }

    /// Indexes that fit, and indexes that overflow. The first window always stays.
    public static func fit(
        _ frame: CGRect, _ specs: [WindowSpec], gap: Double, max: Int, _ options: LayoutOptions = .init()
    ) -> (kept: [Int], over: [Int]) {
        var options = options
        options.strict = true
        var kept: [Int] = [], over: [Int] = []
        for i in specs.indices {
            let candidate = (kept + [i]).map { specs[$0] }
            if kept.isEmpty || (candidate.count <= max && arrange(frame, candidate, gap: gap, options) != nil) {
                kept.append(i)
            } else {
                over.append(i)
            }
        }
        return (kept, over)
    }

    /// Largest strip of `frame` that no obstacle touches. The whole frame when less than `minShare` of it
    /// would be left: then covering the obstacle is better than unusable windows.
    public static func freeArea(_ frame: CGRect, _ obstacles: [CGRect], minShare: Double) -> CGRect {
        var area = frame
        for obstacle in obstacles {
            let hit = area.intersection(obstacle)
            guard !hit.isNull, hit.width > 0, hit.height > 0 else { continue }
            let strips = [
                CGRect(x: area.minX, y: area.minY, width: hit.minX - area.minX, height: area.height),
                CGRect(x: hit.maxX, y: area.minY, width: area.maxX - hit.maxX, height: area.height),
                CGRect(x: area.minX, y: area.minY, width: area.width, height: hit.minY - area.minY),
                CGRect(x: area.minX, y: hit.maxY, width: area.width, height: area.maxY - hit.maxY),
            ]
            area = strips.dropFirst().reduce(strips[0]) { surface($1) > surface($0) ? $1 : $0 }
        }
        return surface(area) < minShare * surface(frame) ? frame : area
    }

    private static func surface(_ rect: CGRect) -> Double { rect.width * rect.height }

    /// Splits `total` by weight, but never gives an item less than its minimum; nil when they do not fit.
    private static func split(_ total: Double, mins: [Double], weights: [Double]) -> [Double]? {
        guard mins.reduce(0, +) <= total else { return nil }
        var out = mins, left = total
        var free = Array(mins.indices)
        while !free.isEmpty {
            let share = left / free.reduce(0) { $0 + weights[$1] }
            let small = free.filter { share * weights[$0] < mins[$0] }
            if small.isEmpty {
                for i in free { out[i] = share * weights[i] }
                break
            }
            for i in small { left -= mins[i] }
            free.removeAll(where: small.contains)
        }
        return out
    }

    /// Rectangles of the specs in these rows, with their comfort score.
    private static func place(
        _ frame: CGRect, _ specs: [WindowSpec], _ rows: [Range<Int>], _ gap: Double
    ) -> (rects: [CGRect], score: Double)? {
        let rowMins = rows.map { row in specs[row].reduce(0) { max($0, $1.size.minH) } }
        let rowWeights = rows.map { row in specs[row].reduce(0) { max($0, $1.size.weight) } }
        guard let heights = split(frame.height - gap * Double(rows.count + 1), mins: rowMins, weights: rowWeights)
        else { return nil }
        var rects: [CGRect] = [], score = 0.0, y = frame.minY + gap
        for (row, height) in zip(rows, heights) {
            let widths = split(
                frame.width - gap * Double(row.count + 1),
                mins: specs[row].map(\.size.minW), weights: specs[row].map(\.size.weight)
            )
            guard let widths else { return nil }
            var x = frame.minX + gap
            for (spec, width) in zip(specs[row], widths) {
                rects.append(CGRect(x: x, y: y, width: width, height: height))
                score += spec.size.weight * min(1, width / spec.size.idealW) * min(1, height / spec.size.idealH)
                x += width + gap
            }
            y += height + gap
        }
        return (rects, score)
    }

    private static func evenRows(_ n: Int, _ count: Int) -> [Range<Int>] {
        var from = 0
        return (0..<count).map { r in
            let size = n / count + (r < n % count ? 1 : 0)
            defer { from += size }
            return from..<(from + size)
        }
    }

    /// Best arrangement in rows of all the specs, in their order. `accept` can refuse a split.
    private static func search(
        _ frame: CGRect, _ specs: [WindowSpec], _ gap: Double, accept: ([Range<Int>]) -> Bool = { _ in true }
    ) -> [CGRect]? {
        var best: (rects: [CGRect], score: Double)?
        func consider(_ rows: [Range<Int>]) {
            guard accept(rows), let new = place(frame, specs, rows, gap) else { return }
            if best.map({ new.score > $0.score + 1e-6 }) ?? true { best = new }
        }
        func attempt(_ rows: inout [Range<Int>], from: Int) {
            guard from < specs.count else { return consider(rows) }
            for end in stride(from: specs.count, to: from, by: -1) {
                rows.append(from..<end)
                attempt(&rows, from: end)
                rows.removeLast()
            }
        }
        if specs.count > maxSearch {
            for count in 1...specs.count { consider(evenRows(specs.count, count)) }
        } else {
            var rows: [Range<Int>] = []
            attempt(&rows, from: 0)
        }
        return best?.rects
    }

    /// The same search with x and y exchanged, so each "row" is a column.
    private static func columns(
        _ frame: CGRect, _ specs: [WindowSpec], _ gap: Double, _ max: Int?, alone: Set<Int>
    ) -> [CGRect]? {
        func turn(_ r: CGRect) -> CGRect { CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) }
        let turned = specs.map { WindowSpec($0.size.turned) }
        return search(turn(frame), turned, gap) { columns in
            if let max, columns.count > max { return false }
            return columns.allSatisfy { $0.count == 1 || alone.isDisjoint(with: $0) }
        }?.map(turn)
    }

    /// Gives a column of its own to as many `alone` windows as fit, the first ones before the others.
    private static func columnsByPriority(
        _ frame: CGRect, _ specs: [WindowSpec], _ gap: Double, _ max: Int?
    ) -> [CGRect]? {
        var list = specs.indices.filter { specs[$0].alone }
        while !list.isEmpty {
            if let rects = columns(frame, specs, gap, max, alone: Set(list)) { return rects }
            list.removeLast()
        }
        return nil
    }

    /// The first window gets `ratio` of the long side of the frame, the others share the rest.
    private static func mainAndRest(
        _ frame: CGRect, _ specs: [WindowSpec], _ gap: Double, _ ratio: Double
    ) -> [CGRect]? {
        var main = frame, rest = frame
        if frame.width >= frame.height {
            main.size.width = (frame.width - gap) * ratio + gap // both parts include the gap between them
            rest.origin.x = frame.minX + main.width - gap
            rest.size.width = frame.width - main.width + gap
        } else {
            main.size.height = (frame.height - gap) * ratio + gap
            rest.origin.y = frame.minY + main.height - gap
            rest.size.height = frame.height - main.height + gap
        }
        let others = Array(specs.dropFirst())
        guard let first = search(main, [specs[0]], gap),
              let more = columnsByPriority(rest, others, gap, nil) ?? search(rest, others, gap)
        else { return nil }
        return first + more
    }

    /// The grid that the settings ask for; nil if it does not fit. `plain`: a plain grid is as good, because
    /// nothing was asked or this frame has no room for full-height columns.
    private static func wanted(
        _ frame: CGRect, _ specs: [WindowSpec], _ gap: Double, _ options: LayoutOptions
    ) -> (rects: [CGRect]?, plain: Bool) {
        if options.mode == .main, specs.count > 1 {
            // The size of the main one gives way before a window leaves: first smaller, then larger.
            for (limit, step) in [(0.3, -0.05), (0.8, 0.05)] {
                // Adds the step each time: `stride` multiplies it, and its rounding leaves out the 0.3.
                var ratio = options.mainRatio
                while step < 0 ? ratio >= limit : ratio <= limit {
                    if let rects = mainAndRest(frame, specs, gap, ratio) { return (rects, false) }
                    ratio += step
                }
            }
            return (nil, false)
        }
        let max = options.mode == .columns ? options.maxColumns : nil
        let plain = !specs.contains(where: \.alone) || max == 1 || frame.width < frame.height
        return (columnsByPriority(frame, specs, gap, max), plain)
    }
}
