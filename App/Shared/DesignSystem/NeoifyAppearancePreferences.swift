import Foundation

enum NeoifyPreferencesKey {
    static let dynamicAmbientEnabled = "neoify.dynamicAmbientEnabled"
    static let hapticsEnabled = "neoify.hapticsEnabled"
    static let showRemainingTime = "neoify.showRemainingTime"
    static let libraryGridLayout = "neoify.libraryGridLayout"
    static let desktopSplitStageEnabled = "neoify.desktopSplitStageEnabled"
}

enum NeoifyUserPreferences {
    static var isDynamicAmbientEnabled: Bool {
        if UserDefaults.standard.object(forKey: NeoifyPreferencesKey.dynamicAmbientEnabled) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: NeoifyPreferencesKey.dynamicAmbientEnabled)
    }

    static var isHapticsEnabled: Bool {
        if UserDefaults.standard.object(forKey: NeoifyPreferencesKey.hapticsEnabled) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: NeoifyPreferencesKey.hapticsEnabled)
    }
}
