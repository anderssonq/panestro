import Testing
@testable import PanestroCore

struct RetryTests {
    @Test func waitsLongerEachTimeAndGivesUp() {
        var retry = Retry(), now = 100.0, waits: [Double] = []
        for late in 1...7 {
            retry.wasLate(now)
            #expect(retry.hasGivenUp == (late > 3))
            var wait = 0.0
            while !retry.isDue(now + wait) { wait += 0.5 }
            waits.append(wait)
            now += wait
        }
        #expect(waits == [1, 2, 4, 8, 16, 16, 16], "after it gives up it still asks, so a recovered app comes back")
    }

    /// Two screens in one round, or a tick for another reason, do not use up the patience.
    @Test func earlyCallsDoNotCount() {
        var retry = Retry()
        retry.wasLate(100)
        let before = retry
        for i in 0..<20 { retry.wasLate(100 + Double(i) * 0.04) }
        #expect(retry == before)
        #expect(!retry.hasGivenUp)
        #expect(retry.isDue(101))
    }
}
