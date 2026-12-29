import Foundation
import Testing
@testable import PanestroCore

/// The same answers as the Lua version (Fixtures/golden.lua).
struct GoldenTests {
    private struct Rect: Decodable {
        let x, y, w, h: Double
        var cg: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    }

    private struct Spec: Decodable {
        let minW, minH, idealW, idealH, weight: Double
        let alone: Bool
    }

    private struct Options: Decodable {
        let mode: String
        let maxColumns: Int
        let mainRatio: Double
        let strict: Bool
    }

    private struct Case: Decodable {
        let frame: Rect
        let gap: Double
        let max: Int
        let specs: [Spec]
        let opts: Options
        let rects: [Rect]?
        let kept: [Int]
        let over: Int
        let obstacles: Lenient
        let free: Rect
    }

    /// Lua writes an empty list as {}.
    private struct Lenient: Decodable {
        let rects: [Rect]
        init(from decoder: Decoder) throws {
            rects = (try? decoder.singleValueContainer().decode([Rect].self)) ?? []
        }
    }

    private struct Point: Decodable {
        let style: String
        let t, p: Double
    }

    private struct Golden: Decodable {
        let cases: [Case]
        let motion: [Point]
    }

    private let golden: Golden

    init() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/golden", withExtension: "json"))
        golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    @Test func layoutMatchesLua() throws {
        #expect(golden.cases.count == 900)
        #expect(golden.cases.contains { $0.rects == nil } && golden.cases.contains { !$0.obstacles.rects.isEmpty })
        for (i, c) in golden.cases.enumerated() {
            let specs = c.specs.map {
                WindowSpec(
                    SizeSpec(minW: $0.minW, minH: $0.minH, idealW: $0.idealW, idealH: $0.idealH, weight: $0.weight),
                    alone: $0.alone
                )
            }
            let options = LayoutOptions(
                mode: try #require(LayoutMode(rawValue: c.opts.mode)), maxColumns: c.opts.maxColumns,
                mainRatio: c.opts.mainRatio, strict: c.opts.strict
            )
            let rects = Layout.arrange(c.frame.cg, specs, gap: c.gap, options)
            #expect(rects?.count == c.rects?.count, "case \(i)")
            for (got, want) in zip(rects ?? [], c.rects ?? []) {
                #expect(Motion.near(got, want.cg, 0.01), "case \(i): \(got) is not \(want)")
            }
            let fit = Layout.fit(c.frame.cg, specs, gap: c.gap, max: c.max, options)
            #expect(fit.kept.map { $0 + 1 } == c.kept && fit.over.count == c.over, "fit of case \(i)")
            let free = Layout.freeArea(c.frame.cg, c.obstacles.rects.map(\.cg), minShare: 0.25)
            #expect(Motion.near(free, c.free.cg, 0.01), "free area of case \(i)")
        }
    }

    @Test func motionMatchesLua() throws {
        for point in golden.motion {
            let style = try #require(MotionStyle(rawValue: point.style))
            #expect(abs(Motion.progress(style, point.t) - point.p) < 1e-9)
        }
    }
}
