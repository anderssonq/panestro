import AppKit

/// What Quartz says about the windows. It also lists the windows of apps that refuse Accessibility.
enum WindowList {
    struct Entry {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let alpha: Double

        /// Visible and not a small helper.
        var isLarge: Bool { alpha > 0 && frame.width >= 200 && frame.height >= 200 }
    }

    /// Normal windows (layer 0) on screen, front to back.
    static func onScreen() -> [Entry] { read(.optionOnScreenOnly) }

    /// Also those that are not on screen.
    static func all() -> [Entry] { read(.optionAll) }

    private static func read(_ which: CGWindowListOption) -> [Entry] {
        guard let list = CGWindowListCopyWindowInfo([which, .excludeDesktopElements], kCGNullWindowID) as? [NSDictionary] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer] as? Int) == 0,
                  let id = (info[kCGWindowNumber] as? NSNumber)?.uint32Value,
                  let pid = (info[kCGWindowOwnerPID] as? NSNumber)?.int32Value,
                  let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return Entry(id: id, pid: pid, frame: frame, alpha: (info[kCGWindowAlpha] as? Double) ?? 1)
        }
    }
}
