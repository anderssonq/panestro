import AppKit

/// What Quartz says about the windows on screen. It also lists the windows of apps that refuse Accessibility.
enum WindowList {
    struct Entry {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let alpha: Double
    }

    /// Normal windows (layer 0) on screen, front to back.
    static func onScreen() -> [Entry] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else { return [] }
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
