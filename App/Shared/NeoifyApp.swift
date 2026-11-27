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
    #if os(macOS)
    @State private var commandRouter = MacCommandRouter()
    #endif

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            rootContent
                .trackArtworkPalette(
                    url: session.playerStore.currentTrack?.artworkURL,
                    store: session.artworkPaletteStore
                )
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
            let isAuthenticated = (session.currentUser != nil)
            let hasTrack = (session.playerStore.currentTrack != nil)

            CommandMenu("播放控制") {
                Button(session.playerStore.isPlaying ? "暂停" : "播放") {
                    Task { await session.playerStore.togglePlayPause() }
                }
                .keyboardShortcut("p", modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("上一首") {
                    Task { await session.playerStore.skipToPrevious() }
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("下一首") {
                    Task { await session.playerStore.skipToNext() }
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])
                .disabled(!isAuthenticated)

                Divider()

                Button("快退 10 秒") {
                    session.playerStore.seekRelative(byMilliseconds: -10_000)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(!isAuthenticated || !hasTrack)

                Button("快进 10 秒") {
                    session.playerStore.seekRelative(byMilliseconds: 10_000)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(!isAuthenticated || !hasTrack)

                Divider()

                Button("增大音量") {
                    session.playerStore.adjustVolume(by: 10)
                }
                .keyboardShortcut(.upArrow, modifiers: [.command])
                .disabled(!isAuthenticated || !session.playerStore.canAdjustVolume)

                Button("减小音量") {
                    session.playerStore.adjustVolume(by: -10)
                }
                .keyboardShortcut(.downArrow, modifiers: [.command])
                .disabled(!isAuthenticated || !session.playerStore.canAdjustVolume)

                Button(session.playerStore.isMuted ? "恢复音量" : "静音") {
                    session.playerStore.toggleMute()
                }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!isAuthenticated || !session.playerStore.canAdjustVolume)

                Divider()

                Button(session.playerStore.shuffleEnabled ? "关闭随机播放" : "开启随机播放") {
                    Task { await session.playerStore.toggleShuffle() }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!isAuthenticated || !hasTrack)

                Button("切换循环模式") {
                    Task { await session.playerStore.cycleRepeatMode() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!isAuthenticated || !hasTrack)

                Button((session.playerStore.isCurrentTrackSaved ?? false) ? "取消收藏当前曲目" : "收藏当前曲目") {
                    Task { await session.toggleCurrentTrackFavorite() }
                }
                .keyboardShortcut("l", modifiers: [.command])
                .disabled(!isAuthenticated || !hasTrack)

                Divider()

                Button("立即同步状态") {
                    Task { await session.playerStore.refreshPlaybackState(includeQueue: true) }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!isAuthenticated)
            }

            CommandMenu("前往") {
                Button("现正播放") {
                    commandRouter.navigate(to: .nowPlaying)
                }
                .keyboardShortcut("1", modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("全局搜索") {
                    commandRouter.navigate(to: .search)
                }
                .keyboardShortcut("2", modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("快速搜索") {
                    commandRouter.navigate(to: .search)
                }
                .keyboardShortcut("f", modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("我点赞的歌曲") {
                    commandRouter.navigate(to: .likedSongs)
                }
                .keyboardShortcut("3", modifiers: [.command])
                .disabled(!isAuthenticated)

                Button("设置") {
                    commandRouter.navigate(to: .settings)
                }
                .keyboardShortcut("4", modifiers: [.command])
                .disabled(!isAuthenticated)

                Divider()

                Button("切换同步歌词") {
                    commandRouter.toggleLyrics()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!isAuthenticated || !hasTrack)

                Button("播放队列") {
                    commandRouter.openQueue()
                }
                .keyboardShortcut("q", modifiers: [.command, .shift])
                .disabled(!isAuthenticated)

                Button("切换播放设备") {
                    commandRouter.openDevices()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!isAuthenticated)

                Divider()

                Button("新建歌单…") {
                    commandRouter.openCreatePlaylist()
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(!isAuthenticated)
            }

            CommandGroup(after: .help) {
                Button("键盘快捷键速查表") {
                    commandRouter.toggleShortcutsSheet()
                }
                .keyboardShortcut("/", modifiers: [.command])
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
            macOSRootView(
                session: session,
                commandRouter: commandRouter,
                focusNowPlayingTrigger: $focusNowPlayingTrigger
            )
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
