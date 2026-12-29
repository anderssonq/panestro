import Foundation
import PanestroCore

/// The settings on disk.
enum SettingsStore {
    private static let key = "settings", importedKey = "importedFromHammerspoon"

    static func load() -> Settings {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: importedKey) {
            defaults.set(true, forKey: importedKey)
            // The Lua version kept them in the preferences of Hammerspoon. They stay there.
            let old = CFPreferencesCopyAppValue(
                "WindowGrid.settings" as CFString, "org.hammerspoon.Hammerspoon" as CFString
            )
            if defaults.object(forKey: key) == nil, old != nil { save(Settings(old)) }
        }
        return Settings(defaults.dictionary(forKey: key))
    }

    /// nil goes back to the defaults.
    static func save(_ settings: Settings?) {
        UserDefaults.standard.set(settings?.json, forKey: key)
    }
}
