import AppKit
import PanestroCore

/// Watches the windows and decides the grid of each space.
final class GridController {
    /// One display and the space that it shows.
    private struct Place {
        let screen: NSScreen
        let uuid: String
        let space: UInt64
        let isUser: Bool
    }

    /// What is on screen: ids and the screen of each window, not sizes, so that a window resized by hand
    /// keeps its size until a window opens, closes or changes place.
    private struct Signature: Equatable {
        struct Window: Equatable {
            let id: CGWindowID
            let screen: String?
            let frame: CGRect? // only when the grid goes around it, so its size matters
        }

        var windows: [Window]
        var areas: [CGRect]
        var spaces: [UInt64]
    }

    private struct Known {
        let bundle: String
        let area: CGRect // of the screen, to make the spec again when the settings change
        let spec: WindowSpec
        let rank: Int
    }

    private struct Grid: Equatable {
        let area: CGRect
        let windows: [CGWindowID]
    }

    private static let interval = 0.25
    private static let settle = 0.15 // seconds that a change must last
    private static let quietAfter = 3.0 // seconds with no hands on the Mac; then most ticks do nothing
    private static let quietSkips = 4
    private static let busyLimit = 40.0 // seconds; longer than the longest move
    private static let glowLimit = 15.0 // a window that waited longer for its glow is not new any more
    private static let maxFails = 3 // attempts to move a window before it stays where it is
    private static let emptySpaceWindows = 3 // helper windows that macOS keeps in a space with no apps
    private static let maxLooks = 8 // times to look again at a window that its app does not list yet

    private(set) var isPaused = false
    var isPanelOpen: () -> Bool = { false }
    var onRefresh: () -> Void = {}

    private var config: Config
    private let animator = Animator()
    private let mover = SpaceMover()

    private var waiting: Set<UInt64> = [] // spaces: a window has to move out, once the user is idle
    private var order: [UInt64: [CGWindowID]] = [:] // space -> windows at the last look, in grid order: what the panel draws
    private var slots = Slots<UInt64, CGWindowID>() // the place of each window, also of those that are away for a moment
    private var known: [CGWindowID: Known] = [:] // also windows of spaces that are not visible
    private var learned: [String: CGSize] = [:] // bundle -> real minimum size that the app enforces
    private var floating: Set<CGWindowID> = [] // left alone by the user
    private var fails: [CGWindowID: Int] = [:] // failed attempts to move it to another space
    private var placed: [UInt64: Grid] = [:] // the last grid of each space
    private var checks: [UInt64: Task<Void, Never>] = [:] // what is left to do after a grid; a newer grid cancels it
    private var areas: [UInt64: CGRect] = [:] // the part of the screen that the grid may use
    private var unreachable: Set<CGWindowID> = [] // its app refuses Accessibility
    private var looks: [CGWindowID: Int] = [:] // looks at a window that its app does not list
    private var old: Set<CGWindowID> = [] // already there at the first look at their space: no glow
    private var lastEntry: [CGWindowID: WindowList.Entry] = [:] // where each window of the grid was seen last
    private var fresh: [CGWindowID: Double] = [:] // time when it appeared: its glow is still to come

    private var timer: Timer?
    private var confirm: Timer?
    private var watch = ChangeWatch<Signature>(settle: GridController.settle - 0.01)
    private var retries: [pid_t: Retry] = [:] // apps of the grid that did not answer
    private var skipped = 0
    private var move: (task: Task<Void, Never>, since: Double)?

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ config: Config) {
        self.config = config
    }

    var isRunning: Bool { timer != nil }

    // MARK: - Controls

    func start() {
        let timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = Self.interval / 10
        self.timer = timer
    }

    func setPaused(_ value: Bool) {
        isPaused = value
        stopEverything()
    }

    /// At the end of the app: never leave the mouse pressed or a window in the middle of its way.
    func shutDown() {
        timer?.invalidate()
        isPaused = true
        stopEverything(isEnd: true)
    }

    func arrangeNow() {
        guard move == nil else { return }
        fails = [:]
        slots.show(only: [])
        arrangeAll(force: true)
    }

    /// Returns true when the window in use floats now, nil when there is none.
    func toggleFloat() -> Bool? {
        guard let id = AXWindow.focused()?.id else { return nil }
        watch.forget()
        placed = [:]
        if floating.remove(id) != nil { return false }
        floating.insert(id)
        return true
    }

    /// Lets go of a window on its way to another space: the user takes over. Returns false when nothing moved.
    @discardableResult
    func stopMove() -> Bool {
        guard move != nil else { return false }
        cancelMove()
        return true
    }

    /// Shows `space` on `screen` and gives the focus to `window`. The grid waits meanwhile, as in a move.
    func jump(to space: UInt64, on screen: NSScreen, window: (id: CGWindowID, pid: pid_t)?) {
        stopMove()
        startMove { [self] in
            for _ in 0..<2 where !isShown(space) { // a press can get lost
                try await mover.show(space, on: screen, quickly: true)
            }
            if !isShown(space) {
                Overlay.say("Panestro could not get there")
            } else if let window {
                try await focus(window.id, of: window.pid, in: space)
            }
        }
    }

    private func focus(_ id: CGWindowID, of pid: pid_t, in space: UInt64) async throws {
        for _ in 0..<10 { // an app lists its window some time after the space is there
            guard case .windows(let windows) = AXWindow.all(of: pid) else { break } // it refuses, or it hangs
            if let window = windows.first(where: { $0.id == id }) { return window.focus() }
            try await pause(0.1)
        }
        // Out of reach, see managedWindows. If it closed meanwhile, its app could take the user to another space.
        if Spaces.containing(window: id).contains(space) { NSRunningApplication(processIdentifier: pid)?.activate() }
    }

    /// The grid does nothing until `work` ends.
    private func startMove(_ work: @escaping () async throws -> Void) {
        let task = Task {
            do {
                try await work()
                try Task.checkCancellation()
                move = nil
                watch.forget()
            } catch {} // cancelled: whoever did it already cleaned up
        }
        move = (task, now)
    }

    func use(_ config: Config) {
        self.config = config
        placed = [:]
        fails = [:]
        waiting = []
        watch.forget() // the next tick makes the grids again
        slots.show(only: [])
        known = known.mapValues { makeKnown($0.bundle, $0.area) }
        for (space, ids) in order { order[space] = sorted(ids.filter { known[$0] != nil }) }
        onRefresh()
    }

    private func stopEverything(isEnd: Bool = false) {
        for check in checks.values { check.cancel() }
        checks = [:]
        cancelMove(isEnd: isEnd)
        animator.finish(wait: isEnd ? 1 : 0)
    }

    private func cancelMove(isEnd: Bool = false) {
        move?.task.cancel()
        move = nil
        watch.forget()
        mover.letGo(isEnd: isEnd)
    }

    // MARK: - Tick

    private func tick() {
        if let move, now - move.since > Self.busyLimit {
            NSLog("panestro: a move did not finish, starting again")
            cancelMove()
        }
        guard !isPaused, move == nil, NSEvent.pressedMouseButtons == 0, !animator.isActive else { return }
        let isSettled = watch.isSettled && retries.isEmpty && waiting.isDisjoint(with: watch.last?.spaces ?? [])
        if isSettled, SpaceMover.idleTime > Self.quietAfter, skipped < Self.quietSkips {
            skipped += 1
            return
        }
        skipped = 0

        let places = self.places()
        if !waiting.isEmpty, places.contains(where: { waiting.contains($0.space) }), userIsIdle() {
            return arrangeAll(force: false)
        }
        let windows = WindowList.onScreen()
        for window in windows where lastEntry[window.id] != nil { lastEntry[window.id] = window }
        switch watch.look(signature(places, windows), now: now) {
        case .same:
            guard retries.values.contains(where: { $0.isDue(now) }) else { return }
        case .wait: return confirmSoon()
        case .changed: break
        }
        arrangeAll(force: false)
        prune() // after the grids: a closed tab leaves its place to the next one
        onRefresh()
    }

    /// Looks again before the next tick, so that a new window does not wait for it.
    private func confirmSoon() {
        confirm?.invalidate()
        confirm = Timer.scheduledTimer(withTimeInterval: Self.settle, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func signature(_ places: [Place], _ windows: [WindowList.Entry]) -> Signature {
        Signature(
            windows: windows.map { window in
                .init(
                    id: window.id, screen: place(of: window.frame, in: places)?.uuid,
                    frame: unreachable.contains(window.id) ? window.frame : nil
                )
            }.sorted { $0.id < $1.id },
            areas: places.map(\.screen.workArea),
            spaces: places.map(\.space)
        )
    }

    private func places() -> [Place] {
        let displays = Spaces.displays()
        return NSScreen.screens.compactMap { screen in
            guard let uuid = screen.uuid, let display = displays.first(where: { $0.uuid == uuid }) else { return nil }
            let isUser = display.all.first { $0.id == display.active }?.isUser ?? false
            return Place(screen: screen, uuid: uuid, space: display.active, isUser: isUser)
        }
    }

    /// The screen that shows the largest part of the window.
    private func place(of frame: CGRect, in places: [Place]) -> Place? {
        func shown(_ place: Place) -> Double {
            let part = place.screen.fullArea.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return places.max { shown($0) < shown($1) }.flatMap { shown($0) > 0 ? $0 : nil }
    }

    /// With the settings or the jump bar open no window leaves: the user is busy there.
    private func userIsIdle() -> Bool {
        !isPanelOpen() && SpaceMover.handsOff(config.idleSeconds)
    }

    /// Forgets closed windows.
    private func prune() {
        let ids = Set(known.keys).union(floating).union(fails.keys).union(unreachable).union(fresh.keys)
            .union(looks.keys).union(old)
        for id in ids where Spaces.containing(window: id).isEmpty {
            known[id] = nil
            floating.remove(id)
            fails[id] = nil
            unreachable.remove(id)
            fresh[id] = nil
            looks[id] = nil
            slots.remove(id)
            old.remove(id)
            lastEntry[id] = nil
        }
        waiting.formIntersection(Spaces.displays().flatMap(\.all).map(\.id))
        animator.prune()
    }

    // MARK: - Windows

    private func makeKnown(_ bundle: String, _ area: CGRect) -> Known {
        var size = config.apps[bundle] ?? config.usual
        let real = learned[bundle] ?? .zero, priority = config.priority(of: bundle)
        size.minW = min(max(size.minW, real.width), area.width - 2 * config.gap)
        size.minH = min(max(size.minH, real.height), area.height - 2 * config.gap)
        return Known(
            bundle: bundle, area: area, spec: WindowSpec(size, alone: priority == .high), rank: priority.rank
        )
    }

    private func sorted(_ ids: [CGWindowID]) -> [CGWindowID] {
        byRank(ids, rank)
    }

    private func rank(_ id: CGWindowID) -> Int { known[id]?.rank ?? 0 }

    /// The window that goes first, when the user asked for that.
    private func windowInUse() -> CGWindowID? {
        guard config.focusFirst, let app = NSWorkspace.shared.frontmostApplication,
              retries[app.processIdentifier] == nil // it hangs: do not wait for it again
        else { return nil }
        return AXWindow.focused()?.id
    }

    private func isManaged(_ window: AXWindow, in space: UInt64) -> Bool {
        !floating.contains(window.id) && window.isStandard && !window.isFullScreen
            && Spaces.containing(window: window.id) == [space] // more than one: shown on every space
            && window.isResizable
    }

    /// Managed windows of the space that `place` shows, in the order of `slots`. The last ones are the first to leave when there is no room.
    ///
    /// Some apps refuse Accessibility (seen: Claude), so nothing can move their windows. The grid leaves
    /// their place free instead of covering them.
    ///
    /// nil when an app of the grid does not answer now: its windows keep their place, and `retries` says when
    /// to ask it again. After some tries it counts as one that refuses.
    private func managedWindows(on place: Place, in places: [Place]) -> [AXWindow]? {
        let entries = WindowList.onScreen()
        var apps: [pid_t: (bundle: String, windows: [AXWindow]?, isRegular: Bool)] = [:]
        var here: [CGWindowID: AXWindow] = [:], arrived: [WindowList.Entry] = [], obstacles: [CGRect] = []
        for entry in entries {
            guard self.place(of: entry.frame, in: places)?.uuid == place.uuid else {
                if unreachable.contains(entry.id) { obstacles.append(entry.frame) } // part of it can be here
                continue
            }
            if apps[entry.pid] == nil {
                guard let app = NSRunningApplication(processIdentifier: entry.pid) else { continue }
                let bundle = app.bundleIdentifier ?? ""
                // The process too: out of the .app there is no bundle id.
                if config.ignores(bundle) || entry.pid == getpid() { continue }
                let isOurs = entries.contains {
                    $0.pid == entry.pid && isInGrid($0.id)
                }
                let windows = ask(entry.pid, isOurs: isOurs)
                if windows == nil, let retry = retries[entry.pid], !retry.hasGivenUp { return nil }
                apps[entry.pid] = (bundle, windows, app.activationPolicy == .regular)
            }
            guard let app = apps[entry.pid] else { continue }
            if let window = app.windows?.first(where: { $0.id == entry.id }) {
                unreachable.remove(entry.id)
                looks[entry.id] = nil
                guard isManaged(window, in: place.space) else { continue }
                here[entry.id] = window
                arrived.append(entry)
                known[entry.id] = makeKnown(app.bundle, place.screen.workArea)
            } else if app.isRegular, entry.isLarge {
                if app.windows == nil {
                    unreachable.insert(entry.id)
                    obstacles.append(entry.frame)
                }
                // An app that is opening does not list its window yet.
                let count = looks[entry.id, default: 0]
                looks[entry.id] = count + 1
                if count < Self.maxLooks { watch.forget() }
            }
        }
        areas[place.space] = Layout.freeArea(place.screen.workArea, obstacles, minShare: 0.25)
        if slots[place.space] == nil { old.formUnion(Spaces.windows(in: place.space)) }
        let now = self.now, entry = Dictionary(uniqueKeysWithValues: arrived.map { ($0.id, $0) })
        slots.replaceTabs(in: place.space, arrived.map(\.id)) { old, new in
            guard let last = lastEntry[old], let new = entry[new] else { return false }
            return last.pid == new.pid && Motion.near(last.frame, new.frame, 2)
        }
        let before = slots[place.space] ?? []
        for entry in arrived {
            if !before.contains(entry.id), !old.contains(entry.id) { fresh[entry.id] = now }
            lastEntry[entry.id] = entry
        }
        let visible = before.isEmpty ? inReadingOrder(arrived, on: place) : arrived.map(\.id)
        let ids = slots.look(at: place.space, visible, first: windowInUse, rank: rank) {
            Spaces.containing(window: $0) == [place.space]
        }
        order[place.space] = ids
        return ids.compactMap { here[$0] }
    }

    /// Nobody knows the order of these windows yet, and the list has the one in use first: the order that they
    /// already have on the screen moves them less.
    private func inReadingOrder(_ entries: [WindowList.Entry], on place: Place) -> [CGWindowID] {
        let ids = entries.map(\.id)
        return Reading.order(of: entries.map(\.frame), rank: { rank(ids[$0]) }) { order in
            rects(place, order.compactMap { known[ids[$0]]?.spec })
        }.map { ids[$0] }
    }

    /// The windows of an app; nil when it refuses or does not answer. `isOurs`: it has windows in the grid, so
    /// it answered before, and being late only means that it is busy.
    private func ask(_ pid: pid_t, isOurs: Bool) -> [AXWindow]? {
        if let retry = retries[pid], !retry.isDue(now) { return nil }
        switch AXWindow.all(of: pid) {
        case .windows(let windows):
            retries[pid] = nil
            return windows
        case .late where isOurs: retries[pid, default: Retry()].wasLate(now)
        case .late, .refused: retries[pid] = nil
        }
        return nil
    }

    private func area(of space: UInt64, on screen: NSScreen) -> CGRect { areas[space] ?? screen.workArea }

    // MARK: - Grid

    private func arrangeAll(force: Bool) {
        let places = self.places()
        slots.show(only: Set(places.map(\.space)))
        let started = now
        for place in places where move == nil && place.isUser {
            arrange(place, in: places, force: force)
        }
        retries = retries.filter { !$0.value.isDue(started) } // nobody asked them: their windows are not here
    }

    private func arrange(_ place: Place, in places: [Place], force: Bool) {
        guard let windows = managedWindows(on: place, in: places) else { return }
        let space = place.space
        let grid = Grid(area: area(of: space, on: place.screen), windows: windows.map(\.id))
        let canMove = !isPaused && userIsIdle()
        if windows.isEmpty {
            // Away for a moment, as while the space changes, the last grid still counts.
            if (slots[space] ?? []).isEmpty {
                placed[space] = nil
                waiting.remove(space)
            }
            return
        }
        guard force || (waiting.contains(space) && canMove) || placed[space] != grid else { return }
        waiting.remove(space)
        let extra = firstOverflow(place, windows)
        if let extra, canMove { return moveOut(extra, from: place) }
        placed[space] = grid
        // Everything is visible meanwhile, only smaller. The window moves when the user is idle.
        if extra != nil { waiting.insert(space) }
        show(windows, on: place)
    }

    /// Rectangles for `specs`. When minimums do not fit (nowhere to overflow), shrinks them until they do:
    /// first a little, to keep the main window and the priority columns, then as much as it takes.
    private func rects(_ place: Place, _ specs: [WindowSpec]) -> [CGRect] {
        let area = area(of: place.space, on: place.screen)
        var options = config.layoutOptions(screen: place.uuid)
        let steps = stride(from: 10, through: 7, by: -1).map { ($0, true) }
            + stride(from: 10, through: 0, by: -1).map { ($0, false) }
        for (scale, strict) in steps {
            options.strict = strict
            let smaller = specs.map { spec in
                var spec = spec
                spec.size.minW *= Double(scale) / 10
                spec.size.minH *= Double(scale) / 10
                return spec
            }
            if let rects = Layout.arrange(area, smaller, gap: config.gap, options) { return rects }
        }
        return []
    }

    /// Applies the grid, lights up the new windows and learns from the apps that refuse their size.
    private func show(_ windows: [AXWindow], on place: Place) {
        let space = place.space
        checks[space]?.cancel()
        let rects = rects(place, windows.compactMap { known[$0.id]?.spec })
        guard rects.count == windows.count else { return }
        let moves = zip(windows, rects).map { (window: $0, to: $1) }
        let seconds = animator.run(moves, config.animation)
        checks[space] = Task {
            // A newer grid of this space cancels the task, and then no line after a wait runs.
            @MainActor func undisturbed() -> Bool {
                move == nil && !isPaused && NSEvent.pressedMouseButtons == 0
                    && self.places().contains { $0.space == space }
            }
            do {
                try await pause(seconds + 0.05)
                guard move == nil else { return }
                let isSeen = undisturbed()
                for (window, rect) in moves {
                    let age = now - (fresh.removeValue(forKey: window.id) ?? -.infinity)
                    if isSeen, age < Self.glowLimit, config.animation.halo { Overlay.glow(rect) }
                }
                try await pause(0.35)
                try await animationsEnd()
                guard undisturbed() else { return }
                // Twice, so that a slow app is not taken for one that refuses to shrink.
                var still = config.animation
                still.style = .none
                _ = animator.run(moves, still)
                try await pause(0.4)
                try await animationsEnd()
                guard undisturbed() else { return }
                learn(moves, in: space)
            } catch {} // cancelled
        }
    }

    private func animationsEnd() async throws {
        while animator.isActive { try await pause(0.05) }
    }

    /// Learns the minimum size of the apps that did refuse to shrink. One that hung never got its size.
    private func learn(_ moves: [(window: AXWindow, to: CGRect)], in space: UInt64) {
        let visible = Set(WindowList.onScreen().map(\.id))
        if moves.contains(where: { visible.contains($0.window.id) && !animator.didAnswer($0.window) }) {
            placed[space] = nil // its app hung on the way: make the grid again, `retries` says when
            watch.forget()
        }
        var grew: Set<String> = []
        for (window, rect) in moves where visible.contains(window.id) && animator.didAnswer(window) {
            guard let bundle = known[window.id]?.bundle, let frame = window.frame else { continue }
            let real = learned[bundle] ?? .zero
            let size = CGSize(
                width: max(real.width, frame.width > rect.width + 4 ? frame.width : 0),
                height: max(real.height, frame.height > rect.height + 4 ? frame.height : 0)
            )
            if size != real {
                learned[bundle] = size
                grew.insert(bundle)
            }
        }
        guard !grew.isEmpty else { return }
        for (space, grid) in placed where grid.windows.contains(where: { known[$0].map { grew.contains($0.bundle) } ?? false }) {
            placed[space] = nil
        }
        watch.forget()
    }

    // MARK: - Overflow

    private func firstOverflow(_ place: Place, _ windows: [AXWindow]) -> AXWindow? {
        guard config.overflow else { return nil }
        return overflow(of: windows.compactMap { known[$0.id]?.spec }, in: place.space, on: place)
            .map { windows[$0] }.first { fails[$0.id, default: 0] < Self.maxFails }
    }

    /// Indexes of the windows that do not fit in `space`, one of the screen of `place`.
    private func overflow(of specs: [WindowSpec], in space: UInt64, on place: Place) -> [Int] {
        Layout.fit(
            area(of: space, on: place.screen), specs, gap: config.gap, max: config.maxWindows,
            config.layoutOptions(screen: place.uuid)
        ).over
    }

    /// First other space of the screen with room for the window `new`: one already seen, or an empty one.
    private func spaceWithRoom(_ place: Place, for new: CGWindowID, in spaces: [Spaces.Space]) -> UInt64? {
        for space in spaces where space.id != place.space && space.isUser {
            guard let ids = slots[space.id] else {
                if isEmpty(space.id) { return space.id }
                continue
            }
            let there = ids.filter { isInGrid($0) && Spaces.containing(window: $0).contains(space.id) }
            let specs = sorted(there + [new]).compactMap { known[$0]?.spec } // the order that the grid will have
            if overflow(of: specs, in: space.id, on: place).isEmpty { return space.id }
        }
        return nil
    }

    /// Also true for a window that is away for a moment: its place waits for it.
    private func isInGrid(_ id: CGWindowID) -> Bool {
        known[id].map { !config.ignores($0.bundle) && !floating.contains(id) } ?? false
    }

    private func isEmpty(_ space: UInt64) -> Bool {
        Spaces.windows(in: space).filter { Spaces.containing(window: $0).count == 1 }.count <= Self.emptySpaceWindows
    }

    private func moveOut(_ window: AXWindow, from place: Place) {
        placed[place.space] = nil
        checks[place.space]?.cancel()
        startMove { [self] in try await carry(window, from: place) }
    }

    /// Moves one window to another space. Stays with it if the user was using it; otherwise comes back.
    private func carry(_ window: AXWindow, from place: Place) async throws {
        let id = window.id, screen = place.screen
        let focused = AXWindow.focused(), front = NSWorkspace.shared.frontmostApplication
        var spaces = spaces(of: place)
        func fail(_ why: String, count: Int = 1) {
            fails[id, default: 0] += count
            NSLog("panestro: window \(id) did not move: \(why)")
        }

        func giveBackFocus() {
            if let focused, focused.id != id {
                focused.focus()
            } else if focused == nil {
                front?.activate() // its window is out of reach, see managedWindows
            }
        }

        var target = spaceWithRoom(place, for: id, in: spaces)
        if target == nil {
            guard spaces.count < config.maxSpaces else {
                return fail("the screen already has \(config.maxSpaces) spaces", count: Self.maxFails)
            }
            target = try await mover.addSpace(on: screen)
            if let target { slots.add(target) }
            spaces = self.spaces(of: place)
        }
        guard let target else { return fail("the new space was not created") }

        let result = try await mover.carry(window, on: screen, to: target, idle: config.idleSeconds)
        var side: Overlay.Side?
        switch result {
        case .user: // the next grid tries again; the user may already be in another space
            if isShown(place.space) { giveBackFocus() }
            return
        case .failed: fail("could not be carried to space \(target)")
        case .moved:
            order[place.space]?.removeAll { $0 == id }
            order[target, default: []].append(id)
            slots.move(id, to: target)
            placed[target] = nil
            fails[id] = nil
            fresh[id] = nil
            if focused?.id == id { return }
            if let from = spaces.firstIndex(where: { $0.id == place.space }),
               let to = spaces.firstIndex(where: { $0.id == target }) {
                side = to > from ? .right : .left
            }
        }
        if !isShown(place.space) { try await mover.show(place.space, on: screen) }
        giveBackFocus()
        if let side, config.animation.halo, isShown(place.space), let bundle = known[id]?.bundle {
            Overlay.edgeGlow(screen.workArea, side, icon: AppInfo.icon(of: bundle))
        }
    }

    private func spaces(of place: Place) -> [Spaces.Space] {
        Spaces.display(place.uuid)?.all ?? []
    }

    private func isShown(_ space: UInt64) -> Bool {
        Spaces.displays().contains { $0.active == space }
    }

    // MARK: - Panel

    /// What the panel draws for each screen: the grid that its visible space gets.
    func previews() -> [[String: Any]] {
        places().map { place in
            let area = place.screen.workArea
            let apps = (order[place.space] ?? []).compactMap { known[$0] }.filter { !config.ignores($0.bundle) }
            let rects = zip(rects(place, apps.map(\.spec)), apps).map { rect, app in
                [
                    "x": rect.minX - area.minX, "y": rect.minY - area.minY, "w": rect.width, "h": rect.height,
                    "app": app.bundle,
                ] as [String: Any]
            }
            return [
                "id": place.uuid, "name": place.screen.localizedName, "w": area.width, "h": area.height,
                "layout": config.layoutOptions(screen: place.uuid).mode.rawValue, "rects": rects,
            ]
        }
    }
}
