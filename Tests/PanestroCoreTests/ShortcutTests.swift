import Testing
@testable import PanestroCore

struct ShortcutTests {
    @Test func theDefaultIsOptionCommandP() {
        #expect(Settings(nil).resolve().jump.text == "⌥⌘P")
        #expect(Shortcut.jump.isAllowed)
    }

    @Test func aSavedOneWinsAndSurvivesTheDisk() {
        let keys = Shortcut(key: 40, [.control, .shift, .option], name: "K")
        let settings = Settings(["jump": keys.json])
        #expect(settings.resolve().jump == keys)
        #expect(keys.text == "⌃⌥⇧K")
        #expect(Settings(settings.json) == settings)
    }

    @Test func keysThatPeopleNeedAreNotAllowed() {
        for modifiers: Shortcut.Modifiers in [[], .shift, .command, [.command, .shift], .option, .control] {
            #expect(!Shortcut(key: 8, modifiers, name: "C").isAllowed)
        }
        #expect(Shortcut(key: 49, .option, name: "Space").isAllowed)
        #expect(Shortcut(key: 49, .control, name: "Space").isAllowed)
        #expect(!Shortcut(key: 49, .command, name: "Space").isAllowed)
    }

    @Test func badInputGivesTheDefault() {
        let bad: [Any] = [
            7, [String: Any](), ["key": 35, "modifiers": 10], ["key": 999, "modifiers": 10, "name": "P"],
            ["key": 35, "modifiers": 99, "name": "P"], ["key": 35, "modifiers": 10, "name": ""],
            ["key": 8, "modifiers": 8, "name": "C"],
        ]
        for raw in bad { #expect(Settings(["jump": raw]).resolve().jump == .jump) }
    }
}
