import AppKit

/// Names and icons of the installed apps.
enum AppInfo {
    private static var icons: [String: String] = [:] // bundle -> data URL

    static func name(of bundle: String) -> String? {
        url(of: bundle)?.deletingPathExtension().lastPathComponent
    }

    static func icon(of bundle: String) -> NSImage? {
        url(of: bundle).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// The icon as a PNG for a web page.
    static func iconURL(of bundle: String) -> String? {
        if let known = icons[bundle] { return known }
        guard let icon = icon(of: bundle),
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 80, bitsPerSample: 8, samplesPerPixel: 4,
                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
              )
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: CGRect(x: 0, y: 0, width: 80, height: 80))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let url = "data:image/png;base64," + png.base64EncodedString()
        icons[bundle] = url
        return url
    }

    private static func url(of bundle: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
    }
}
