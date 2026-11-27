#if os(macOS)
import AppKit
import Observation
import SwiftUI

enum NowPlayingStagePanel: String, CaseIterable, Identifiable {
    case lyrics = "歌词"
    case queue = "待播队列"
    case devices = "播放设备"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .lyrics: return "quote.bubble"
        case .queue: return "list.bullet"
        case .devices: return "hifispeaker.2"
        }
    }
}

/// Coordinates macOS menu bar keyboard shortcuts with the main window's navigation and panels.
@MainActor
@Observable
final class MacCommandRouter {
    var requestedDestination: MacSidebarDestination?
    var destinationRequestID: Int = 0
    var toggleLyricsTrigger: Int = 0
    var openQueueTrigger: Int = 0
    var openDevicesTrigger: Int = 0
    var createPlaylistTrigger: Int = 0
    var showShortcutsSheet: Bool = false

    func navigate(to destination: MacSidebarDestination) {
        requestedDestination = destination
        destinationRequestID += 1
    }

    func toggleLyrics() {
        toggleLyricsTrigger += 1
    }

    func openQueue() {
        openQueueTrigger += 1
    }

    func openDevices() {
        openDevicesTrigger += 1
    }

    func openCreatePlaylist() {
        createPlaylistTrigger += 1
    }

    func toggleShortcutsSheet() {
        showShortcutsSheet.toggle()
    }
}

private struct MacCommandRouterKey: EnvironmentKey {
    static let defaultValue: MacCommandRouter? = nil
}

extension EnvironmentValues {
    var macCommandRouter: MacCommandRouter? {
        get { self[MacCommandRouterKey.self] }
        set { self[MacCommandRouterKey.self] = newValue }
    }
}

/// Safely intercepts bare Spacebar key-down events for Play/Pause without hijacking text input fields.
@MainActor
final class SpacebarShortcutMonitor {
    private var monitor: Any?

    func start(
        isEnabled: @escaping @MainActor () -> Bool,
        onSpacebar: @escaping @MainActor () -> Void
    ) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Key code 49 = Space; ignore if any modifier keys are held or key is auto-repeating.
            guard event.keyCode == 49,
                  !event.isARepeat else {
                return event
            }
            let meaningfulModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard meaningfulModifiers.isEmpty else {
                return event
            }

            let shouldConsume = MainActor.assumeIsolated {
                guard isEnabled(), !Self.isEditingText else {
                    return false
                }
                onSpacebar()
                return true
            }
            return shouldConsume ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private static var isEditingText: Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        if responder is NSText || responder is NSTextView {
            return true
        }
        let className = NSStringFromClass(type(of: responder))
        return className.contains("TextField")
            || className.contains("TextView")
            || className.contains("SearchField")
            || className.contains("Editor")
    }
}
#endif
