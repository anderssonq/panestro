import AppKit
import PanestroCore
import UniformTypeIdentifiers
import WebKit

/// The settings window (panel.html) and the messages with it.
final class SettingsPanel: NSObject {
    private let controller: GridController
    private var settings: Settings
    private var window: NSPanel?
    private var web: WKWebView?
    private var unzoomed: CGRect? // frame before the zoom, to go back to it
    private let recorder = ShortcutRecorder()
    private var picked: Set<String> = [] // apps added by hand with "Choose another app"

    init(_ controller: GridController, _ settings: Settings) {
        self.controller = controller
        self.settings = settings
    }

    var onShortcut: (Shortcut) -> Void = { _ in }

    /// In use: open and not in the Dock.
    var isOpen: Bool { window.map { !$0.isMiniaturized } ?? false }

    func open() {
        if window == nil { makeWindow() }
        window?.deminiaturize(nil)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        if isOpen { send("preview", controller.previews()) }
    }

    private func makeWindow() {
        guard let url = Bundle.main.url(forResource: "panel", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8)
        else { return Overlay.say("panel.html is missing") }
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let size = CGSize(width: min(860, area.width - 40), height: min(760, area.height - 40))
        // HUD gives glass behind the page, but macOS draws no buttons in it except a small close one, so the
        // page has its own. The empty title bar is there to drag.
        let window = NSPanel(
            contentRect: CGRect(
                x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height
            ),
            styleMask: [.titled, .miniaturizable, .resizable, .utilityWindow, .hudWindow],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.appearance = NSAppearance(named: .darkAqua) // dark glass, also when macOS is in light mode
        window.delegate = self

        let setup = WKWebViewConfiguration()
        setup.userContentController.add(WeakHandler(self), name: "grid")
        let web = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: setup)
        web.setValue(false, forKey: "drawsBackground") // no public way to see the glass behind the page
        web.autoresizingMask = [.width, .height]
        web.loadHTMLString(html, baseURL: nil)
        window.contentView = web
        unzoomed = nil
        self.window = window
        self.web = web
    }

    private func send(_ function: String, _ data: Any) {
        guard let json = try? JSONSerialization.data(withJSONObject: data),
              let text = String(data: json, encoding: .utf8)
        else { return }
        web?.evaluateJavaScript("\(function)(\(text))")
    }

    private func sendAll() {
        let config = settings.resolve()
        send("load", [
            "saved": settings.json,
            "now": [
                "gap": config.gap, "maxWindows": config.maxWindows, "maxColumns": config.maxColumns,
                "mainRatio": config.mainRatio, "overflow": config.overflow,
                "focusFirst": config.focusFirst, "ignore": config.ignore, "jump": config.jump.text,
                "animation": [
                    "style": config.animation.style.rawValue, "duration": config.animation.duration,
                    "halo": config.animation.halo,
                ] as [String: Any],
                "reduceMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                "reduceTransparency": NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
            ] as [String: Any],
            "previews": controller.previews(),
            "apps": apps(config),
            "logo": AppInfo.iconURL(of: Config.ownBundle) ?? "",
        ])
    }

    /// Open apps, apps with settings and apps picked by hand; only the installed ones.
    private func apps(_ config: Config) -> [[String: Any]] {
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier))
        let all = running.union(config.apps.keys).union(config.ignore.keys).union(config.priorities.keys)
            .union(picked).subtracting([Config.ownBundle])
        return all.compactMap { bundle in AppInfo.name(of: bundle).map { (bundle, $0) } }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
            .map { bundle, name in
                var app: [String: Any] = ["id": bundle, "name": name, "open": running.contains(bundle)]
                app["icon"] = AppInfo.iconURL(of: bundle)
                return app
            }
    }

    private func use(_ new: Settings?) {
        settings = new ?? Settings(nil)
        SettingsStore.save(new)
        let config = settings.resolve()
        controller.use(config)
        onShortcut(config.jump)
    }

    /// The page shows the answer, and saves the keys as any other change.
    private func record() {
        // Without the keyboard no key would arrive, and nothing would end it.
        guard window?.isKeyWindow == true else { return send("recorded", [String: Any]()) }
        recorder.start { [weak self] result in
            switch result {
            case .keys(let keys): self?.send("recorded", ["saved": keys.json, "text": keys.text])
            case .refused(let why): self?.send("recorded", ["why": why])
            case .cancelled: self?.send("recorded", [String: Any]())
            }
        }
    }

    private func pickApp() {
        let dialog = NSOpenPanel()
        dialog.message = "Choose an app"
        dialog.directoryURL = URL(filePath: "/Applications")
        dialog.allowedContentTypes = [.application]
        guard dialog.runModal() == .OK, let url = dialog.url, let bundle = Bundle(url: url)?.bundleIdentifier else {
            return
        }
        picked.insert(bundle)
        sendAll()
    }

    /// Fills the screen, or goes back to the size it had. After a move or a resize by hand it fills again.
    private func zoom() {
        guard let window, let full = window.screen?.visibleFrame else { return }
        if let before = unzoomed, Motion.near(window.frame, full, 2) {
            window.setFrame(before, display: true)
            unzoomed = nil
        } else {
            unzoomed = window.frame
            window.setFrame(full, display: true)
        }
    }

    fileprivate func receive(_ body: [String: Any]) {
        switch body["action"] as? String {
        case "ready": sendAll()
        case "change": use(Settings(body["settings"]))
        case "reset":
            recorder.cancel()
            use(nil)
            sendAll()
        case "pick": Task { pickApp() } // not inside the callback of the page: the dialog would stop it
        case "record": record()
        case "stopRecord": recorder.stop()
        case "close": window?.close()
        case "minimize": window?.miniaturize(nil)
        case "zoom": zoom()
        default: break
        }
    }
}

extension SettingsPanel: NSWindowDelegate {
    func windowDidResignKey(_ notification: Notification) { recorder.cancel() }

    func windowWillClose(_ notification: Notification) {
        recorder.cancel()
        window = nil
        web = nil
    }
}

/// The page keeps its handler alive, so it must not hold the panel.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var panel: SettingsPanel?

    init(_ panel: SettingsPanel) {
        self.panel = panel
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { panel?.receive(body) }
    }
}
