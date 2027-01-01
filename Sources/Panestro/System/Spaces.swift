import AppKit

/// Reads the spaces of macOS through SkyLight, which has no public header.
enum Spaces {
    struct Display {
        let uuid: String
        let active: UInt64
        let all: [Space]
    }

    struct Space {
        let id: UInt64
        let isUser: Bool // false: full screen or tiled
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias CopyDisplays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyWindows = @convention(c) (
        Int32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    private struct API {
        let connection: Int32
        let displays: CopyDisplays
        let spaces: CopySpaces
        let windows: CopyWindows
    }

    private static let api: API? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let connection = dlsym(library, "SLSMainConnectionID"),
              let displays = dlsym(library, "SLSCopyManagedDisplaySpaces"),
              let spaces = dlsym(library, "SLSCopySpacesForWindows"),
              let windows = dlsym(library, "SLSCopyWindowsWithOptionsAndTags")
        else { return nil }
        return API(
            connection: unsafeBitCast(connection, to: Connection.self)(),
            displays: unsafeBitCast(displays, to: CopyDisplays.self),
            spaces: unsafeBitCast(spaces, to: CopySpaces.self),
            windows: unsafeBitCast(windows, to: CopyWindows.self)
        )
    }()

    /// False when a macOS update removed a function that this needs.
    static var isAvailable: Bool { api != nil }

    static func displays() -> [Display] {
        guard let api, let list = api.displays(api.connection)?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        return list.compactMap { display in
            guard var uuid = display["Display Identifier"] as? String,
                  let active = id(of: display["Current Space"]),
                  let spaces = display["Spaces"] as? [[String: Any]]
            else { return nil }
            if uuid == "Main" { uuid = NSScreen.screens.first?.uuid ?? uuid } // the displays share their spaces
            return Display(uuid: uuid, active: active, all: spaces.compactMap { space in
                id(of: space).map { Space(id: $0, isUser: (space["type"] as? Int) == 0) }
            })
        }
    }

    static func display(_ uuid: String?) -> Display? {
        displays().first { $0.uuid == uuid }
    }

    /// Spaces that show the window; empty when it is closed.
    static func containing(window: CGWindowID) -> [UInt64] {
        guard let api else { return [] }
        let list = api.spaces(api.connection, 7, [NSNumber(value: window)] as CFArray)?.takeRetainedValue()
        return (list as? [NSNumber])?.map(\.uint64Value) ?? []
    }

    /// `onlyShown`: without the minimized and hidden ones, and those that an app closed but keeps.
    static func windows(in space: UInt64, onlyShown: Bool = false) -> [CGWindowID] {
        guard let api else { return [] }
        var set: UInt64 = 0, clear: UInt64 = 0
        let list = api.windows(api.connection, 0, [NSNumber(value: space)] as CFArray, onlyShown ? 2 : 7, &set, &clear)
        return (list?.takeRetainedValue() as? [NSNumber])?.map(\.uint32Value) ?? []
    }

    private static func id(of space: Any?) -> UInt64? {
        ((space as? [String: Any])?["ManagedSpaceID"] as? NSNumber)?.uint64Value
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var uuid: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// The part without the menu bar and the Dock, with y down from the top of the first screen, as
    /// Accessibility and Quartz use it.
    var workArea: CGRect { Self.flip(visibleFrame) }
    var fullArea: CGRect { Self.flip(frame) }

    /// Between the coordinates of AppKit (y up) and those of Accessibility (y down). It is its own inverse.
    static func flip(_ rect: CGRect) -> CGRect {
        let top = screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
}
