import CoreGraphics
import Testing
@testable import PanestroCore

private let wideScreen = CGRect(x: 0, y: 31, width: 1920, height: 1049)
private let tallScreen = CGRect(x: 1920, y: -589, width: 1080, height: 1889)

private func spec(
    _ minW: Double, _ minH: Double, _ idealW: Double = 1000, _ idealH: Double = 900, weight: Double = 1,
    alone: Bool = false
) -> WindowSpec {
    WindowSpec(SizeSpec(minW: minW, minH: minH, idealW: idealW, idealH: idealH, weight: weight), alone: alone)
}

private let plain = spec(500, 400), wide = spec(800, 500, 1200, weight: 1.5)
private let small = spec(400, 300), smallAlone = spec(400, 300, alone: true)
private let reading = spec(800, 480, 1200, weight: 1.5, alone: true), usual = spec(560, 400)

private func rep(_ spec: WindowSpec, _ n: Int) -> [WindowSpec] { Array(repeating: spec, count: n) }

/// Windows in each row, as "3+2".
private func shape(_ rects: [CGRect]?) -> String {
    var rows: [(y: Double, n: Int)] = []
    for r in rects ?? [] {
        if rows.last?.y == r.minY { rows[rows.count - 1].n += 1 } else { rows.append((r.minY, 1)) }
    }
    return rows.map { String($0.n) }.joined(separator: "+")
}

/// All of them, inside the frame and with no overlap.
private func check(_ rects: [CGRect]?, in frame: CGRect, count: Int, _ name: String = "") throws -> [CGRect] {
    let rects = try #require(rects)
    #expect(rects.count == count, "\(name)")
    for (i, a) in rects.enumerated() {
        #expect(frame.insetBy(dx: -0.01, dy: -0.01).contains(a), "\(name) inside")
        for b in rects[(i + 1)...] {
            let hit = a.intersection(b)
            #expect(hit.isNull || hit.width <= 0.01 || hit.height <= 0.01, "\(name) overlap")
        }
    }
    return rects
}

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

/// The grid of the windows that stay, and how many leave.
private func kept(_ frame: CGRect, _ specs: [WindowSpec], _ options: LayoutOptions) -> ([CGRect]?, Int) {
    let fit = Layout.fit(frame, specs, gap: 8, max: 6, options)
    return (Layout.arrange(frame, fit.kept.map { specs[$0] }, gap: 8, options), fit.over.count)
}

struct LayoutTests {
    @Test func shapes() {
        for (i, want) in ["1", "2", "3", "2+2"].enumerated() {
            #expect(shape(Layout.arrange(wideScreen, rep(plain, i + 1), gap: 8)) == want)
        }
        for (i, want) in ["1", "1+1", "1+1+1", "2+2"].enumerated() {
            #expect(shape(Layout.arrange(tallScreen, rep(plain, i + 1), gap: 8)) == want)
        }
        #expect(shape(Layout.arrange(wideScreen, rep(plain, 6), gap: 8)) == "3+3")
        #expect(shape(Layout.arrange(tallScreen, rep(plain, 6), gap: 8)) == "2+2+2")
    }

    @Test func readingAppIsWider() throws {
        let rects = try #require(Layout.arrange(wideScreen, [wide, plain], gap: 8))
        #expect(rects[0].width > rects[1].width)
    }

    @Test func minimumInsideAndNoOverlap() throws {
        for frame in [wideScreen, tallScreen] {
            for n in 1...6 {
                let rects = try check(Layout.arrange(frame, rep(plain, n), gap: 8), in: frame, count: n)
                #expect(rects.allSatisfy { $0.width >= 500 && $0.height >= 400 })
            }
        }
    }

    @Test func overflow() {
        let fit = Layout.fit(wideScreen, rep(wide, 6), gap: 8, max: 8)
        #expect(fit.kept.count == 4 && fit.over.count == 2)
        #expect(Layout.fit(wideScreen, [spec(9999, 1, 1, 1)], gap: 8, max: 8).kept.count == 1)
    }

    @Test func manyWindowsDoNotFreeze() {
        let time = ContinuousClock().measure {
            #expect(Layout.arrange(wideScreen, rep(spec(0, 0), 30), gap: 8)?.count == 30)
        }
        #expect(time < .seconds(0.5))
    }

    @Test func freeArea() {
        let half = CGRect(x: 0, y: 31, width: 960, height: 1049)
        #expect(Layout.freeArea(wideScreen, [half], minShare: 0.25) == CGRect(x: 960, y: 31, width: 960, height: 1049))
        for obstacles in [[], [tallScreen], [wideScreen]] {
            #expect(Layout.freeArea(wideScreen, obstacles, minShare: 0.25).width == 1920)
        }
    }

    @Test(arguments: [LayoutMode.auto, .columns])
    func highPriorityHasItsColumn(mode: LayoutMode) throws {
        let options = LayoutOptions(mode: mode, maxColumns: 3)
        let rects = try check(
            Layout.arrange(wideScreen, [smallAlone] + rep(small, 4), gap: 8, options), in: wideScreen, count: 5
        )
        #expect(near(rects[0].height, 1049 - 16))
        #expect(rects[1].height < 600, "the others share columns")
    }

    @Test func tooManyHighKeepTheFirstColumn() throws {
        let big = spec(560, 400, alone: true)
        let rects = try check(Layout.arrange(wideScreen, [big, big, big, small], gap: 8), in: wideScreen, count: 4)
        #expect(near(rects[0].height, 1049 - 16))
    }

    @Test(arguments: [LayoutMode.auto, .columns, .main])
    func windowLeavesBeforeHighLosesItsColumn(mode: LayoutMode) throws {
        let options = LayoutOptions(mode: mode, maxColumns: 3, mainRatio: 0.6)
        let (rects, over) = kept(wideScreen, [reading, usual, usual, usual], options)
        #expect(near(try check(rects, in: wideScreen, count: 3)[0].height, 1049 - 16))
        #expect(over == 1)
    }

    @Test func mainWindow() throws {
        let options = LayoutOptions(mode: .main, mainRatio: 0.6)
        #expect(near(try #require(kept(wideScreen, rep(usual, 4), options).0)[0].height, 1049 - 16))
        #expect(kept(wideScreen, [usual, reading], options).1 == 0, "it gives way before a window leaves")
        for ratio in [0.3, 0.4, 0.45, 0.8] {
            let (rects, over) = kept(wideScreen, [reading, usual], LayoutOptions(mode: .main, mainRatio: ratio))
            _ = try check(rects, in: wideScreen, count: 2, "main at \(ratio)")
            #expect(over == 0)
        }
        let two = try #require(kept(wideScreen, [reading, reading], options).0)
        #expect(near(two[0].height, 1049 - 16) && near(two[1].height, 1049 - 16))
        for frame in [wideScreen, tallScreen] {
            _ = try check(Layout.arrange(frame, rep(small, 3), gap: 8, options), in: frame, count: 3)
        }
        let half = LayoutOptions(mode: .main, mainRatio: 0.5)
        #expect(near(try #require(Layout.arrange(wideScreen, rep(small, 2), gap: 8, half))[0].width, (1920 - 24) / 2))
        #expect(near(try #require(Layout.arrange(tallScreen, rep(small, 2), gap: 8, half))[0].height, (1889 - 24) / 2))
        #expect(near(try #require(Layout.arrange(wideScreen, [small], gap: 8, half))[0].width, 1920 - 16))
    }

    /// Only 0.3 leaves enough room for the second one, and 0.6 minus six steps of 0.05 is not exactly 0.3.
    @Test func mainWindowShrinksToItsLimit() throws {
        let options = LayoutOptions(mode: .main, mainRatio: 0.6, strict: true)
        let rects = Layout.arrange(wideScreen, [spec(500, 300), spec(1300, 300)], gap: 8, options)
        #expect(near(try check(rects, in: wideScreen, count: 2)[0].width, 565.6))
    }

    @Test func nobodyLeavesForAColumnThatCannotExist() {
        #expect(kept(tallScreen, [reading, usual, usual], LayoutOptions(mode: .auto)).1 == 0)
        #expect(kept(tallScreen, [reading, usual, usual], LayoutOptions(mode: .columns, maxColumns: 1)).1 == 0)
    }

    @Test(arguments: 1...3)
    func columnLimitWins(max: Int) throws {
        let options = LayoutOptions(mode: .columns, maxColumns: max)
        let rects = try check(Layout.arrange(wideScreen, rep(small, 3), gap: 8, options), in: wideScreen, count: 3)
        #expect(Set(rects.map(\.minX)).count <= max)
        let high = try #require(Layout.arrange(wideScreen, rep(smallAlone, 3), gap: 8, options))
        #expect(Set(high.map(\.minX)).count <= max)
    }
}
