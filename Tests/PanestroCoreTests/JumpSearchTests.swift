import Testing
@testable import PanestroCore

struct JumpSearchTests {
    private static func space(_ number: Int) -> JumpItem {
        JumpItem(.space(UInt64(number)), space: "Desktop \(number)", number: number)
    }

    private static func window(_ id: UInt32, in number: Int, _ app: String, _ title: String = "") -> JumpItem {
        JumpItem(.window(id), space: "Desktop \(number)", number: number, app: app, title: title)
    }

    private let items = [
        space(1), window(11, in: 1, "Google Chrome", "Top 5 songs"), window(12, in: 1, "Notes", "Canción número uno"),
        space(5), window(51, in: 5, "Google Chrome", "Mail"), window(52, in: 5, "Claude"),
        JumpItem(.space(7), space: "Safari", number: nil),
        JumpItem(.window(71), space: "Safari", number: nil, app: "Safari", title: "News"),
        space(10), window(101, in: 10, "Terminal"),
    ]

    private func find(_ query: String) -> [JumpItem.Kind] { JumpSearch.results(query, items).map(\.kind) }

    @Test func noWordsGiveTheSpaces() {
        for query in ["", "  ", " - "] {
            #expect(find(query) == [.space(1), .space(5), .space(7), .space(10)])
        }
    }

    @Test func aNumberIsADesktopWithItsWindows() {
        #expect(find("5") == [.space(5), .window(51), .window(52)])
        #expect(find("desktop 5") == [.space(5), .window(51), .window(52)])
    }

    @Test func aTitleWithANumberIsFoundWhenNoDesktopMatches() {
        #expect(find("top 5") == [.window(11)], "nothing in Desktop 5 has the word top")
    }

    @Test func oneIsNotTen() {
        #expect(find("1") == [.space(1), .window(11), .window(12)])
        #expect(find("10") == [.space(10), .window(101)])
    }

    @Test func everyWordMustMatch() {
        #expect(find("chrome") == [.window(11), .window(51)])
        #expect(find("5 chrome") == [.window(51)])
        #expect(find("chrome mail") == [.window(51)])
        #expect(find("chrome zzz").isEmpty)
    }

    @Test func capitalsAndAccentsDoNotCount() {
        #expect(find("CANCION numero") == [.window(12)])
        #expect(find("canción") == [.window(12)])
    }

    @Test func startOfAWordBeatsTheMiddle() {
        let items = [Self.window(1, in: 1, "Barnotes"), Self.window(2, in: 1, "Notes"), Self.window(3, in: 1, "Notesy")]
        #expect(JumpSearch.results("notes", items).map(\.kind) == [.window(2), .window(3), .window(1)])
    }

    @Test func theNameOfAWindowBeatsTheNameOfItsSpace() {
        let items = [Self.window(1, in: 1, "Notes"), Self.window(2, in: 2, "Remote Desktop")]
        #expect(JumpSearch.results("desktop", items).map(\.kind) == [.window(2), .window(1)])
    }

    @Test func aFullScreenSpaceHasTheNameOfItsApp() {
        #expect(find("safari") == [.space(7), .window(71)])
    }
}
