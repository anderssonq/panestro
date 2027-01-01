import AppKit
import PanestroCore

/// A row of the jump panel: what the search needs, and how to get there.
struct JumpRow {
    var item: JumpItem
    let space: UInt64
    let window: (id: CGWindowID, pid: pid_t)? // nil for a space
    let icons: [NSImage] // of the window, or of the apps of the space
    let isCurrent: Bool // the space on screen now
}

/// The spaces of a screen and their windows. It is only to look, so it also has the apps that the grid ignores.
enum JumpList {
    private static let maxIcons = 6

    /// Each space, followed by its windows. They have no title yet.
    static func read(on screen: NSScreen) -> [JumpRow] {
        let displays = Spaces.displays()
        guard let index = displays.firstIndex(where: { $0.uuid == screen.uuid }) else { return [] }
        // Mission Control goes on counting from one display to the next.
        var count = displays[..<index].flatMap(\.all).filter(\.isUser).count
        let entries = Dictionary(WindowList.all().map { ($0.id, $0) }) { first, _ in first }
        var listed: Set<CGWindowID> = [] // a window can change its space in the middle of this
        return displays[index].all.flatMap { space in
            let here = windows(in: space.id, entries).filter { listed.insert($0.id).inserted }
            if space.isUser { count += 1 }
            let number = space.isUser ? count : nil
            let name = number.map { "Desktop \($0)" } ?? here.first?.app.localizedName ?? "Full screen"
            var seen: Set<pid_t> = []
            let apps = here.map(\.app).filter { seen.insert($0.processIdentifier).inserted }
            let isCurrent = space.id == displays[index].active
            let row = JumpRow(
                item: JumpItem(.space(space.id), space: name, number: number), space: space.id, window: nil,
                icons: apps.prefix(maxIcons).compactMap(\.icon), isCurrent: isCurrent
            )
            return [row] + here.map { id, app in
                JumpRow(
                    item: JumpItem(.window(id), space: name, number: number, app: app.localizedName ?? "?"),
                    space: space.id, window: (id, app.processIdentifier), icons: [app.icon].compactMap(\.self),
                    isCurrent: isCurrent
                )
            }
        }
    }

    /// The titles of the windows of `rows`, one app after another as they answer.
    static func titles(of rows: [JumpRow]) -> AsyncStream<[CGWindowID: String]> {
        ask(Dictionary(grouping: rows.compactMap(\.window), by: \.pid).mapValues { Set($0.map(\.id)) })
    }

    /// Not of the main actor, and so its closures can run in other threads.
    nonisolated private static func ask(_ apps: [pid_t: Set<CGWindowID>]) -> AsyncStream<[CGWindowID: String]> {
        AsyncStream { stream in
            let group = DispatchGroup()
            for (pid, ids) in apps {
                DispatchQueue.global(qos: .userInitiated).async(group: group) {
                    stream.yield(AXWindow.titles(of: pid, ids))
                }
            }
            group.notify(queue: .global()) { stream.finish() }
        }
    }

    /// The windows that a person sees in `space`, without small helpers and those that are in every space.
    private static func windows(
        in space: UInt64, _ entries: [CGWindowID: WindowList.Entry]
    ) -> [(id: CGWindowID, app: NSRunningApplication)] {
        Spaces.windows(in: space, onlyShown: true).compactMap { id in
            guard let entry = entries[id], entry.isLarge, entry.pid != getpid(), Spaces.containing(window: id) == [space],
                  let app = NSRunningApplication(processIdentifier: entry.pid), app.activationPolicy == .regular
            else { return nil }
            return (id, app)
        }
    }
}
