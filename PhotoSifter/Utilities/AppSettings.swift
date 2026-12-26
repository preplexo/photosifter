import SwiftUI

@Observable
final class AppSettings {
    private enum Key {
        static let cloud = "allowCloudDownload"
        static let sound = "soundEnabled"
        static let haptics = "hapticsEnabled"
    }

    static let defaultAllowCloudDownload = false
    static let defaultSoundEnabled = true
    static let defaultHapticsEnabled = true

    var allowCloudDownload: Bool {
        didSet { UserDefaults.standard.set(allowCloudDownload, forKey: Key.cloud) }
    }

    var soundEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: Key.sound) }
    }

    var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Key.haptics) }
    }

    init() {
        allowCloudDownload = Self.bool(Key.cloud, default: Self.defaultAllowCloudDownload)
        soundEnabled = Self.bool(Key.sound, default: Self.defaultSoundEnabled)
        hapticsEnabled = Self.bool(Key.haptics, default: Self.defaultHapticsEnabled)
    }

    static var cloudDownloadEnabled: Bool { bool(Key.cloud, default: defaultAllowCloudDownload) }
    static var isSoundEnabled: Bool { bool(Key.sound, default: defaultSoundEnabled) }
    static var isHapticsEnabled: Bool { bool(Key.haptics, default: defaultHapticsEnabled) }

    private static func bool(_ key: String, default fallback: Bool) -> Bool {
        guard UserDefaults.standard.object(forKey: key) != nil else { return fallback }
        return UserDefaults.standard.bool(forKey: key)
    }
}
