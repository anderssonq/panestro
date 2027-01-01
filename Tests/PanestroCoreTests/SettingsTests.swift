import CoreGraphics
import Foundation
import Testing
@testable import PanestroCore

struct SettingsTests {
    private let base = Config()

    @Test func nothingSavedGivesTheDefaults() {
        #expect(Settings(nil).resolve() == base)
        #expect(Settings(["animation": [], "apps": [], "screens": []] as [String: Any]).resolve() == base)
        #expect(base.priority(of: "x").rank == 2)
    }

    @Test func savedValuesWin() {
        let settings = Settings([
            "gap": 20,
            "overflow": false,
            "animation": ["style": "wave", "halo": false],
            "screens": ["A": "columns", "B": "nonsense"],
            "apps": [
                "a.high": ["priority": "high", "size": "compact"],
                "a.low": ["priority": "low", "ignore": true],
                "com.apple.calculator": ["ignore": false],
                Config.ownBundle: ["ignore": false],
            ],
        ] as [String: Any])
        let custom = settings.resolve()
        #expect(custom.gap == 20)
        #expect(custom.overflow == false)
        #expect(custom.animation == Animation(style: .wave, duration: base.animation.duration, halo: false))
        #expect(custom.layoutOptions(screen: "A").mode == .columns)
        #expect(custom.layoutOptions(screen: "B").mode == base.layout)
        #expect(custom.apps["a.high"] == .compact)
        #expect(custom.priority(of: "a.high").rank > custom.priority(of: "x").rank)
        #expect(custom.priority(of: "x").rank > custom.priority(of: "a.low").rank)
        #expect(custom.ignores("a.low"))
        #expect(!custom.ignores("com.apple.calculator"))
        #expect(custom.ignores(Config.ownBundle), "the panel stays out")
        #expect(Settings(settings.json) == settings, "nothing is lost on disk")
    }

    @Test func focusedWindowFirstIsOffUntilAsked() {
        #expect(!base.focusFirst)
        let settings = Settings(["focusFirst": true])
        #expect(settings.resolve().focusFirst)
        #expect(Settings(settings.json) == settings, "nothing is lost on disk")
        #expect(Settings(["focusFirst": 1]).focusFirst == nil, "a number is not a boolean")
    }

    @Test func badInputIsDroppedOrLimited() {
        let bad = Settings([
            "gap": 9999, "maxWindows": 0, "maxColumns": "3", "mainRatio": Double.nan, "overflow": 1,
            "animation": 7, "apps": ["x": 1],
        ] as [String: Any])
        #expect(bad.gap == 40)
        #expect(bad.maxWindows == 1)
        #expect(bad.maxColumns == nil, "text is not a number")
        #expect(bad.mainRatio == nil)
        #expect(bad.overflow == nil, "a number is not a boolean")
        #expect(bad.apps.isEmpty)
        #expect(Settings(["gap": true]).gap == nil, "a boolean is not a number")
    }
}

struct MotionTests {
    @Test(arguments: [MotionStyle.smooth, .spring, .wave])
    func startsAndEnds(style: MotionStyle) {
        #expect(Motion.progress(style, 0) == 0)
        #expect(Motion.progress(style, 1) == 1)
        #expect(abs(Motion.progress(style, 0.9999) - 1) < 0.01, "no jump at the end")
    }

    @Test func springGoesALittlePastTheEnd() {
        let top = (1...100).map { Motion.progress(.spring, Double($0) / 100) }.max()!
        #expect(top > 1.01 && top < 1.08)
    }

    @Test func totals() {
        #expect(Motion.total(.none, duration: 0.35, count: 5) == 0)
        #expect(abs(Motion.total(.wave, duration: 0.3, count: 3) - 0.42) < 0.01)
    }

    @Test func between() {
        let from = CGRect(x: 0, y: 0, width: 100, height: 100), to = CGRect(x: 10, y: 0, width: 200, height: 100)
        #expect(Motion.between(from, to, 0.5).width == 150)
    }
}
