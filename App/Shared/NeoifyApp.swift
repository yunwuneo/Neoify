import NeoifyCore
import SwiftUI
import WidgetKit

@main
struct NeoifyApp: App {
    static let mainWindowID = "main-window"

    @Environment(\.scenePhase) private var scenePhase

    @State private var session = AppSessionStore(
        onWidgetSnapshotChanged: {
            WidgetCenter.shared.reloadTimelines(ofKind: NeoifySharedIdentifiers.widgetKind)
        }
    )
    @State private var authPresenter = WebAuthSessionPresenter()
    @State private var isMainWindowActive = true
    @State private var isMenuBarPopoverVisible = false
    @State private var focusNowPlayingTrigger = 0

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            rootContent
                .task {
                    await session.bootstrap()
                    syncPollingVisibility()
                }
                .onOpenURL { url in
                    Task {
                        let deepLink = await session.handleIncomingURL(url)
                        if deepLink == .openNowPlaying {
                            focusNowPlayingTrigger += 1
                        }
                        syncPollingVisibility()
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    isMainWindowActive = (newPhase == .active)
                    syncPollingVisibility()
                    if newPhase == .background, session.currentUser != nil {
                        session.playerStore.publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
                    }
                }
        }
        #if os(macOS)
        .commands {
            CommandMenu("播放控制") {
                Button(session.playerStore.isPlaying ? "暂停" : "播放") {
                    Task { await session.playerStore.togglePlayPause() }
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(session.currentUser == nil)

                Button("上一首") {
                    Task { await session.playerStore.skipToPrevious() }
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
                .disabled(session.currentUser == nil)

                Button("下一首") {
                    Task { await session.playerStore.skipToNext() }
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])
                .disabled(session.currentUser == nil)

                Divider()

                Button("立即同步状态") {
                    Task { await session.playerStore.refreshPlaybackState(includeQueue: true) }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(session.currentUser == nil)
            }
        }
        #endif

        #if os(macOS)
        MenuBarExtra {
            MenuBarPlayerView(
                session: session,
                authPresenter: authPresenter,
                onPopoverVisibilityChange: { visible in
                    isMenuBarPopoverVisible = visible
                    syncPollingVisibility()
                }
            )
        } label: {
            Label(
                session.playerStore.currentTrack?.name ?? "Neoify",
                systemImage: session.playerStore.isPlaying ? "waveform" : "music.note"
            )
        }
        .menuBarExtraStyle(.window)
        #endif
    }

    @ViewBuilder
    private var rootContent: some View {
        switch session.phase {
        case .loading:
            ProgressView("正在初始化 Neoify…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .needsClientID, .unauthenticated:
            OnboardingView(session: session, authPresenter: authPresenter)
        case .authenticated:
            #if os(iOS)
            iOSRootView(session: session, focusNowPlayingTrigger: $focusNowPlayingTrigger)
            #elseif os(macOS)
            macOSRootView(session: session, focusNowPlayingTrigger: $focusNowPlayingTrigger)
            #endif
        }
    }

    private func syncPollingVisibility() {
        #if os(macOS)
        let shouldPoll = isMainWindowActive || isMenuBarPopoverVisible
        #else
        let shouldPoll = isMainWindowActive
        #endif
        session.setAppVisibility(shouldPoll)
    }
}
