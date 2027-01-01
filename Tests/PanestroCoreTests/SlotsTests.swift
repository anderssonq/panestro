import CoreGraphics
import Testing
@testable import PanestroCore

struct SlotsTests {
    private var slots = Slots<Int, String>()

    private mutating func look(
        _ visible: [String], in space: Int = 1, first: String? = nil, high: Set<String> = [], away: Set<String> = []
    ) -> [String] {
        slots.look(at: space, visible, first: { first }, rank: { high.contains($0) ? 3 : 2 }, isThere: away.contains)
    }

    /// What is on screen comes front to back, so the window in use is the first of the list.
    @Test mutating func comingBackToASpaceKeepsTheOrder() {
        #expect(look(["a", "b", "c"]) == ["a", "b", "c"])
        #expect(look([], away: ["a", "b", "c"]) == [], "nothing is on screen while the space changes")
        #expect(look(["c", "a", "b"]) == ["a", "b", "c"])
    }

    @Test mutating func comingBackInPartsKeepsTheOrder() {
        _ = look(["a", "b", "c"])
        #expect(look(["c"], away: ["a", "b"]) == ["c"])
        #expect(look(["c", "b"], away: ["a"]) == ["b", "c"])
        #expect(look(["c", "b", "a"]) == ["a", "b", "c"])
    }

    @Test mutating func aClosedWindowLosesItsPlace() {
        _ = look(["a", "b", "c"])
        #expect(look(["b", "c"]) == ["b", "c"])
        #expect(slots[1] == ["b", "c"])
        #expect(look(["a", "b", "c"]) == ["b", "c", "a"])
        slots.remove("b")
        #expect(slots[1] == ["c", "a"])
    }

    @Test mutating func aNewWindowGoesLast() {
        _ = look(["a", "b"])
        #expect(look(["new", "b", "a"]) == ["a", "b", "new"])
    }

    @Test mutating func aMovedWindowIsOnlyInItsNewSpace() {
        _ = look(["a", "b"])
        slots.add(2)
        #expect(slots[2] == [])
        #expect(slots[3] == nil)
        slots.move("a", to: 2)
        #expect(slots[1] == ["b"])
        #expect(slots[2] == ["a"])
    }

    @Test mutating func highPriorityGoesFirst() {
        #expect(look(["a", "b", "c"], high: ["c"]) == ["c", "a", "b"])
        slots.show(only: [])
        #expect(look(["b", "a", "c"], first: "b", high: ["c"]) == ["c", "b", "a"], "before the one in use")
    }

    @Test mutating func theWindowInUseGoesFirstWhenTheSpaceComesBack() {
        _ = look(["a", "b", "c"])
        #expect(look(["c", "a", "b"], first: "c") == ["a", "b", "c"], "a click moves nothing")
        slots.show(only: [1, 2])
        #expect(look(["c", "a", "b"], first: "c") == ["a", "b", "c"], "another screen changed its space")
        slots.show(only: [2])
        #expect(look(["c", "a", "b"], first: "c") == ["c", "a", "b"])
        #expect(look(["b", "c", "a"], first: "b") == ["c", "a", "b"], "and it stays there")
        slots.show(only: [])
        #expect(look(["b", "c", "a"], first: "elsewhere") == ["c", "a", "b"], "it is on another screen")
    }

    @Test mutating func theWindowInUseGoesFirstWhenOneOpensOrCloses() {
        _ = look(["a", "b"])
        #expect(look(["new", "a", "b"], first: "new") == ["new", "a", "b"])
        #expect(look(["b", "a"], first: "b") == ["b", "a"])
    }

    @Test mutating func aTabTakesThePlaceOfTheLastOne() {
        let isTab = { (old: String, new: String) in old.hasPrefix("tab") && new.hasPrefix("tab") }
        _ = look(["tab1", "b"])
        slots.replaceTabs(in: 1, ["tab2", "b"], isSame: isTab)
        #expect(look(["tab2", "b"], first: "b", away: ["tab1"]) == ["tab2", "b"], "it is not news")
        slots.replaceTabs(in: 1, ["tab1", "b"], isSame: isTab)
        #expect(look(["tab1", "b"], away: ["tab2"]) == ["tab1", "b"])
        #expect(slots[1] == ["tab1", "b"], "the tab behind takes no room")
        slots.replaceTabs(in: 1, ["tab1", "tab3", "b"], isSame: isTab)
        #expect(look(["tab1", "tab3", "b"]) == ["tab1", "b", "tab3"], "both are on screen: a new window")
    }
}

struct ReadingTests {
    private let screen = CGRect(x: 0, y: 0, width: 2000, height: 1200)

    /// The grid of the windows in the order 0, 1, 2…, seen by someone who gets them in another order.
    private func check(_ count: Int, _ options: LayoutOptions, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let specs = Array(repeating: WindowSpec(.compact), count: count)
        let rects = try #require(Layout.arrange(screen, specs, gap: 8, options), sourceLocation: sourceLocation)
        let stacked = Array((0..<count).reversed())
        let order = Reading.order(of: stacked.map { rects[$0] }, rank: { _ in 1 }) { _ in rects }
        #expect(order.map { stacked[$0] } == Array(0..<count), sourceLocation: sourceLocation)
    }

    @Test(arguments: 1...6) func aGridKeepsItsOrder(count: Int) throws {
        try check(count, LayoutOptions())
        try check(count, LayoutOptions(mode: .columns, maxColumns: 3))
        try check(count, LayoutOptions(mode: .main))
    }

    @Test func aHigherRankGoesFirst() {
        let frames = [CGRect(x: 0, y: 0, width: 500, height: 900), CGRect(x: 500, y: 0, width: 500, height: 900)]
        #expect(Reading.order(of: frames, rank: { $0 }) { $0.map { frames[$0] } } == [1, 0])
    }

    @Test func aFewPointsOfDifferenceAreTheSameRow() {
        let frames = [CGRect(x: 900, y: 0, width: 800, height: 500), CGRect(x: 0, y: 12, width: 800, height: 500)]
        #expect(Reading.order(of: frames, rank: { _ in 1 }) { _ in [] } == [1, 0])
    }
}
