import Foundation
#if os(iOS)
import UIKit
#endif

/// Semantic tactile feedback coordinator for iOS (safe no-op on macOS).
/// Respects the user's "触觉反馈" setting in `SettingsView`.
@MainActor
enum HapticFeedbackManager {
    static func playPause(willPlay: Bool) {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: willPlay ? .medium : .light)
        generator.prepare()
        generator.impactOccurred(intensity: willPlay ? 0.9 : 0.7)
        #endif
    }

    static func trackSkip() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.prepare()
        generator.impactOccurred(intensity: 0.75)
        #endif
    }

    static func favorite(willSave: Bool) {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        if willSave {
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(.success)
        } else {
            let generator = UIImpactFeedbackGenerator(style: .soft)
            generator.prepare()
            generator.impactOccurred(intensity: 0.65)
        }
        #endif
    }

    static func selection() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
        #endif
    }

    static func scrubStart() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred(intensity: 0.6)
        #endif
    }

    static func scrubCommit() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.prepare()
        generator.impactOccurred(intensity: 0.5)
        #endif
    }

    static func deviceTransfer() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
        #endif
    }

    static func success() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
        #endif
    }

    static func warning() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
        #endif
    }

    static func error() {
        #if os(iOS)
        guard NeoifyUserPreferences.isHapticsEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
        #endif
    }
}
