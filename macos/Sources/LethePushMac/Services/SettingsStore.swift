import Foundation

struct PushSettings: Equatable {
    var serverURL = "http://127.0.0.1:8787"
    var secret = ""
    var name = SettingsStore.defaultDeviceName
    var hotKeyEnabled = true
    var hotKey: HotKeyShortcut = .commandShiftP
}

struct SettingsStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static var defaultDeviceName: String { Host.current().localizedName?.prefix(128).description ?? "Mac" }

    func deviceID() -> String {
        if let stored = defaults.string(forKey: "deviceID") { return stored }
        let value = "mac-" + UUID().uuidString.lowercased()
        defaults.set(value, forKey: "deviceID")
        return value
    }

    func load() -> PushSettings {
        var settings = PushSettings()
        settings.serverURL = defaults.string(forKey: "serverURL") ?? settings.serverURL
        settings.secret = defaults.string(forKey: "channelSecret") ?? settings.secret
        settings.name = defaults.string(forKey: "deviceName") ?? settings.name
        if let enabled = defaults.object(forKey: "hotKeyEnabled") as? Bool {
            settings.hotKeyEnabled = enabled
        }
        if let value = defaults.string(forKey: "hotKey"), let shortcut = HotKeyShortcut(rawValue: value) {
            settings.hotKey = shortcut
        }
        return settings
    }

    func save(_ settings: PushSettings) {
        defaults.set(settings.serverURL, forKey: "serverURL")
        defaults.set(settings.secret, forKey: "channelSecret")
        defaults.set(settings.name, forKey: "deviceName")
        defaults.set(settings.hotKeyEnabled, forKey: "hotKeyEnabled")
        defaults.set(settings.hotKey.rawValue, forKey: "hotKey")
    }
}
