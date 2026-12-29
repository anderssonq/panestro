import AppKit
import Carbon.HIToolbox
import PanestroCore

/// The menu bar icon, the shortcuts and the start and the end of the app.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: GridController
    private let panel: SettingsPanel
    private let about = AboutPanel()
    private var isTrusted = false
    private var activity: NSObjectProtocol?
    private var signals: [DispatchSourceSignal] = []

    override init() {
        let settings = SettingsStore.load()
        controller = GridController(settings.resolve())
        panel = SettingsPanel(controller, settings)
        super.init()
    }

    private var stateName: String {
        if !isTrusted { return "Needs the Accessibility permission" }
        return controller.isPaused ? "Paused" : "Automatic"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Without this macOS slows down the timers of an app with no windows.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching the windows"
        )
        controller.isPanelOpen = { [panel] in panel.isOpen }
        controller.onRefresh = { [panel] in panel.refresh() }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        NSApp.mainMenu = makeMainMenu()
        listenToSignals()
        refresh()
        Hotkeys.add(kVK_ANSI_P) { self.togglePause() }
        Hotkeys.add(kVK_ANSI_G) { self.controller.arrangeNow() }
        Hotkeys.add(kVK_ANSI_F) { self.toggleFloat() }
        Hotkeys.add(kVK_ANSI_S) { self.panel.open() }
        guard Spaces.isAvailable else { return Overlay.say("Panestro does not work with this version of macOS") }
        AXWindow.limitWaits(seconds: 1)
        Task { await startWhenTrusted() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutDown()
    }

    private func startWhenTrusted() async {
        let prompt = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt is not safe for Swift 6
        isTrusted = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        while !isTrusted {
            refresh()
            try? await Task.sleep(for: .seconds(1))
            isTrusted = AXIsProcessTrusted()
        }
        refresh()
        controller.start()
    }

    /// A signal must also let go of the mouse, so it ends the app in the usual way.
    private func listenToSignals() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
    }

    // MARK: - Actions

    @objc private func togglePause() {
        controller.setPaused(!controller.isPaused)
        refresh()
        Overlay.say(controller.isPaused ? "Panestro: paused" : "Panestro: automatic")
    }

    @objc private func arrangeNow() { controller.arrangeNow() }
    @objc private func openPanel() { panel.open() }
    @objc private func openAbout() { about.open() }

    @objc private func toggleFloat() {
        guard let floats = controller.toggleFloat() else { return }
        Overlay.say(floats ? "Window floats" : "Window in the grid")
    }

    // MARK: - Menu

    private func refresh() {
        let name = controller.isPaused || !isTrusted ? "paused" : "auto"
        if let icon = Bundle.main.image(forResource: name) {
            icon.isTemplate = true // macOS colors it for the light or dark bar
            item.button?.image = icon
        } else {
            item.button?.title = "▦"
        }
        item.button?.toolTip = "Panestro: " + stateName
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if controller.isRunning, isTrusted != AXIsProcessTrusted() { // the user can take it away
            isTrusted.toggle()
            refresh()
            if isTrusted, !controller.isPaused { controller.arrangeNow() }
        }
        menu.removeAllItems()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector? = nil, key: String = "") {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = [.control, .option, .command]
            entry.target = self
            entry.isEnabled = action != nil
            menu.addItem(entry)
        }
        add("Panestro: Window Organizer")
        add(stateName)
        menu.addItem(.separator())
        add(controller.isPaused ? "Resume" : "Pause", #selector(togglePause), key: "p")
        add("Arrange now", #selector(arrangeNow), key: "g")
        add("Float or tile this window", #selector(toggleFloat), key: "f")
        menu.addItem(.separator())
        add("Settings…", #selector(openPanel), key: "s")
        add("About Panestro", #selector(openAbout))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Panestro", action: #selector(NSApplication.terminate), keyEquivalent: "")
    }

    /// Never visible, but copy and paste in the settings need it.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let main = NSMenu(), item = NSMenuItem()
        item.submenu = edit
        main.addItem(item)
        return main
    }
}
