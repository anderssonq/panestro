import Foundation
import Testing
@testable import PanestroCore

struct ChangeWatchTests {
    @Test func changeCountsOnceItLasts() {
        var watch = ChangeWatch<String>(settle: 0.15)
        #expect(!watch.isSettled)
        #expect(watch.look("a", now: 0) == .wait)
        #expect(watch.look("a", now: 0.1) == .wait)
        #expect(watch.look("a", now: 0.15) == .changed)
        #expect(watch.look("a", now: 0.4) == .same)
        #expect(watch.isSettled)
    }

    @Test func momentaryStateLeavesNothingBehind() {
        var watch = ChangeWatch<String>(settle: 0.15)
        _ = watch.look("a", now: 0)
        _ = watch.look("a", now: 1)
        #expect(watch.look("b", now: 2) == .wait)
        #expect(!watch.isSettled)
        #expect(watch.look("a", now: 2.25) == .same)
        #expect(watch.isSettled)
        #expect(watch.look("b", now: 60) == .wait, "it has to last again")
    }

    @Test func forgetMakesTheSameStateCountAgain() {
        var watch = ChangeWatch<String>(settle: 0.15)
        _ = watch.look("a", now: 0)
        _ = watch.look("a", now: 1)
        watch.forget()
        #expect(!watch.isSettled)
        #expect(watch.look("a", now: 2) == .wait)
        #expect(watch.look("a", now: 2.2) == .changed)
    }
}

struct PauseTests {
    /// The time is up before the cancel, but the task has not gone on yet.
    @Test @MainActor func lateCancelStillThrows() async {
        var wentOn = false
        let task = Task { @MainActor in
            try await pause(0.02)
            wentOn = true
        }
        await Task.yield()
        usleep(100_000) // the main thread is busy
        task.cancel()
        _ = await task.result
        #expect(!wentOn)
    }
}
