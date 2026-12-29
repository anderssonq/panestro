import AppKit
import PanestroCore

/// Slides windows to their place. Each app has its own queue: while an app resizes a window it does not
/// answer, so a slow one must not hold the others or the main thread.
final class Animator {
    private var movers: [pid_t: AppMover] = [:]

    var isActive: Bool { movers.values.contains(where: \.isActive) }

    /// Moves each window to its rectangle. Returns the seconds that it takes.
    func run(_ moves: [(window: AXWindow, to: CGRect)], _ animation: Animation) -> Double {
        let style = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .none : animation.style
        var count = 0
        for (window, to) in moves {
            guard let from = window.frame else {
                mover(for: window.pid).fail(window.id)
                continue
            }
            let to = Motion.between(to, to, 1)
            if Motion.near(from, to, style == .none ? 1 : 2) {
                movers[window.pid]?.drop(window.id)
                continue
            }
            mover(for: window.pid).add(window.id, AppMover.Move(
                element: window.element, from: from, to: to,
                start: AppMover.now + Motion.delay(style, count),
                duration: style == .none ? 0 : animation.duration,
                style: style, resized: Double(count)
            ))
            count += 1
        }
        return Motion.total(style, duration: animation.duration, count: count)
    }

    /// False when its app hung or closed it, so the last size may never have reached it.
    func didAnswer(_ window: AXWindow) -> Bool { !(movers[window.pid]?.hasFailed(window.id) ?? false) }

    /// Puts every window in its final place now. `wait`: seconds to wait for the apps, at the end of the app.
    func finish(wait: Double = 0) {
        for mover in movers.values { mover.hurry() }
        let limit = AppMover.now + wait
        while isActive, AppMover.now < limit { Thread.sleep(forTimeInterval: 0.01) }
    }

    /// Forgets the apps that are closed.
    func prune() {
        movers = movers.filter { $0.value.isActive || NSRunningApplication(processIdentifier: $0.key) != nil }
    }

    private func mover(for pid: pid_t) -> AppMover {
        if let mover = movers[pid] { return mover }
        let mover = AppMover(pid)
        movers[pid] = mover
        return mover
    }
}

/// The windows of one app that are moving. `lock` protects the variables.
nonisolated private final class AppMover: @unchecked Sendable {
    struct Move {
        let element: AXUIElement
        let from, to: CGRect
        let start: Double
        var duration: Double
        let style: MotionStyle
        /// Time of the last resize; small numbers keep the first turns in order.
        var resized: Double
        /// One resize took too long: it got its final size at once and only slides.
        var isSlow = false
        var token = 0 // a newer move of the same window has another one
    }

    // Measured in Finder: a move takes about 1 ms and a resize 1 to 40 ms. So every window moves in every
    // frame, and the resizes take turns inside the time budget of the frame.
    private static let frame = 1.0 / 60
    private static let budget = 0.012
    private static let slow = 0.05

    private let lock = NSLock()
    private let queue: DispatchQueue
    private var moves: [CGWindowID: Move] = [:]
    private var failed: Set<CGWindowID> = [] // no answer to the last move
    private var running = false
    private var lastToken = 0

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ pid: pid_t) {
        queue = DispatchQueue(label: "panestro.app.\(pid)", qos: .userInteractive)
    }

    var isActive: Bool { lock.withLock { running } }

    func add(_ id: CGWindowID, _ move: Move) {
        lock.withLock {
            lastToken += 1
            failed.remove(id)
            moves[id] = move
            moves[id]?.token = lastToken
            guard !running else { return }
            running = true
            queue.async { self.loop() }
        }
    }

    func drop(_ id: CGWindowID) {
        lock.withLock {
            moves[id] = nil
            failed.remove(id)
        }
    }

    func fail(_ id: CGWindowID) {
        lock.withLock {
            moves[id] = nil
            failed.insert(id)
        }
    }

    func hasFailed(_ id: CGWindowID) -> Bool { lock.withLock { failed.contains(id) } }

    func hurry() {
        lock.withLock {
            for id in moves.keys { moves[id]?.duration = 0 }
        }
    }

    private func loop() {
        while true {
            let started = Self.now
            let current = lock.withLock {
                if moves.isEmpty { running = false }
                return moves
            }
            if current.isEmpty { return }
            step(current)
            let left = Self.frame - (Self.now - started)
            if left > 0 { Thread.sleep(forTimeInterval: left) }
        }
    }

    private func step(_ current: [CGWindowID: Move]) {
        // A pressed button ends the animation: do not fight with the hand of the user.
        let grabbed = CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right)
        var turns: [(id: CGWindowID, move: Move, size: CGSize)] = []
        for (id, move) in current {
            let time = Self.now - move.start
            if grabbed || move.duration <= 0 || time >= move.duration {
                end(id, move, didAnswer: place(move))
            } else if time > 0 {
                let rect = Motion.between(move.from, move.to, Motion.progress(move.style, time / move.duration))
                if !Self.answers(move.element.set(position: rect.origin)) {
                    end(id, move, didAnswer: false)
                } else if !move.isSlow {
                    turns.append((id, move, rect.size))
                }
            }
        }
        turns.sort { $0.move.resized < $1.move.resized } // the one that waits longest goes first
        let started = Self.now
        for (id, move, size) in turns where Self.now - started <= Self.budget {
            var move = move
            move.resized = Self.now
            if !Self.answers(move.element.set(size: size)) {
                end(id, move, didAnswer: false)
                continue
            }
            if Self.now - move.resized > Self.slow {
                move.isSlow = true
                move.element.set(size: move.to.size)
            }
            lock.withLock {
                guard let live = moves[id], live.token == move.token else { return }
                moves[id]?.resized = move.resized
                moves[id]?.isSlow = move.isSlow
            }
        }
    }

    /// The size goes twice: macOS limits it by the place where the window is.
    private func place(_ move: Move) -> Bool {
        guard Self.answers(move.element.set(size: move.to.size)),
              Self.answers(move.element.set(position: move.to.origin))
        else { return false }
        return move.element.size == move.to.size || Self.answers(move.element.set(size: move.to.size))
    }

    /// False when the window is closed or its app hangs: the grid of the others does not wait for it.
    private static func answers(_ error: AXError) -> Bool { error != .invalidUIElement && error != .cannotComplete }

    private func end(_ id: CGWindowID, _ move: Move, didAnswer: Bool) {
        lock.withLock {
            guard moves[id]?.token == move.token else { return }
            moves[id] = nil
            if !didAnswer { failed.insert(id) }
        }
    }
}
