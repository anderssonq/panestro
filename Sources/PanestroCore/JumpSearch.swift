import Foundation

/// A place to go to: a space, or a window of a space.
public struct JumpItem: Sendable {
    public enum Kind: Hashable, Sendable {
        case space(UInt64)
        case window(UInt32)
    }

    public let kind: Kind
    public let space: String // the name that Mission Control shows, as "Desktop 5"
    public let number: Int? // of the desktop; nil in full screen
    public let app: String // empty for a space
    public var title: String // empty when its app does not tell it

    public init(_ kind: Kind, space: String, number: Int?, app: String = "", title: String = "") {
        self.kind = kind
        self.space = space
        self.number = number
        self.app = app
        self.title = title
    }

    public var isSpace: Bool {
        if case .space = kind { true } else { false }
    }
}

/// Finds places by name.
public enum JumpSearch {
    private static let middle = 2 // the word is not at the start of any other
    private static let spaceOfWindow = 3 // worse than any match in the name of the window itself

    /// Items where every word of `query` matches, the best first; equal ones keep their order, spaces before
    /// windows. With no words: only the spaces. A number is a desktop; if that finds nothing, it is a text.
    public static func results(_ query: String, _ items: [JumpItem]) -> [JumpItem] {
        let wanted = words(query)
        guard !wanted.isEmpty else { return items.filter(\.isSpace) }
        let inDesktop = find(wanted, items, numbersAreDesktops: true)
        return inDesktop.isEmpty ? find(wanted, items, numbersAreDesktops: false) : inDesktop
    }

    private static func find(_ wanted: [String], _ items: [JumpItem], numbersAreDesktops: Bool) -> [JumpItem] {
        let hits = items.enumerated().compactMap { index, item in
            distance(wanted, item, numbersAreDesktops).map { (item: item, rank: ($0, item.isSpace ? 0 : 1, index)) }
        }
        return hits.sorted { $0.rank < $1.rank }.map(\.item)
    }

    /// 0 is an exact match; nil when a word is nowhere.
    private static func distance(_ wanted: [String], _ item: JumpItem, _ numbersAreDesktops: Bool) -> Int? {
        let space = words(item.space), own = words(item.app) + words(item.title) // none in a space
        var total = 0
        for word in wanted {
            if numbersAreDesktops, word.allSatisfy(\.isNumber) {
                guard word == item.number.map(String.init) else { return nil }
                continue
            }
            // Not in the middle of the name of a space: "top" is not every desktop.
            let inSpace = name(word, space).flatMap { $0 < middle ? $0 + (item.isSpace ? 0 : spaceOfWindow) : nil }
            guard let best = [name(word, own), inSpace].compactMap(\.self).min() else { return nil }
            total += best
        }
        return total
    }

    private static func name(_ word: String, _ names: [String]) -> Int? {
        if names.contains(word) { return 0 }
        if names.contains(where: { $0.hasPrefix(word) }) { return 1 }
        return names.contains { $0.contains(word) } ? middle : nil
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
