#if os(macOS)
import NeoifyCore
import SwiftUI

enum MacSidebarDestination: Hashable {
    case nowPlaying
    case search
    case archive
    case snapshots
    case aiAssistant
    case likedSongs
    case settings
    case playlist(SpotifyPlaylist)
}

struct macOSRootView: View {
    let session: AppSessionStore
    @Bindable var commandRouter: MacCommandRouter
    @Binding var focusNowPlayingTrigger: Int

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme

    @State private var selection: MacSidebarDestination? = .nowPlaying
    @State private var detailPath = NavigationPath()
    @State private var showCreatePlaylist = false
    @State private var showQueueSheet = false
    @State private var showDevicesSheet = false
    @State private var spacebarMonitor = SpacebarShortcutMonitor()

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: playerStore.currentTrack?.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var isViewingNowPlayingStage: Bool {
        (selection == .nowPlaying || selection == nil) && detailPath.isEmpty
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("控制中心") {
                    HStack {
                        Label("现正播放", systemImage: "play.circle.fill")
                        Spacer(minLength: 4)
                        if playerStore.isPlaying {
                            PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 2, maxHeight: 10)
                        }
                    }
                    .tag(MacSidebarDestination.nowPlaying)

                    Label("搜索", systemImage: "magnifyingglass")
                        .tag(MacSidebarDestination.search)

                    Label("听歌档案", systemImage: "chart.bar.xaxis")
                        .tag(MacSidebarDestination.archive)

                    Label("歌单快照", systemImage: "externaldrive.badge.timemachine")
                        .tag(MacSidebarDestination.snapshots)

                    Label("AI 助手", systemImage: "sparkles")
                        .tag(MacSidebarDestination.aiAssistant)

                    Label("设置", systemImage: "gearshape.fill")
                        .tag(MacSidebarDestination.settings)
                }

                Section("音乐库") {
                    LikedSongsRowView(count: libraryStore.savedTracksTotal, compact: true)
                        .tag(MacSidebarDestination.likedSongs)
                }

                Section("我的歌单") {
                    if libraryStore.isLoadingPlaylists && libraryStore.playlists.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(libraryStore.playlists) { playlist in
                            PlaylistRowView(playlist: playlist, compact: true)
                                .tag(MacSidebarDestination.playlist(playlist))
                                .onAppear {
                                    Task {
                                        await libraryStore.loadMorePlaylistsIfNeeded(currentPlaylistID: playlist.id)
                                    }
                                }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 224, ideal: 256, max: 312)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showCreatePlaylist = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("新建歌单 (⌘N)")

                    Button {
                        Task {
                            async let playlistsTask: Void = libraryStore.loadPlaylists(reset: true)
                            async let savedTask: Void = libraryStore.loadSavedTracks(reset: true)
                            _ = await (playlistsTask, savedTask)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新歌单与我点赞的歌曲")
                }
            }
        } detail: {
            NavigationStack(path: $detailPath) {
                detailRootView
                    .neoifyCatalogDestinations(session: session)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isViewingNowPlayingStage {
                    MiniPlayerBar(session: session) {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                            selection = .nowPlaying
                            detailPath = NavigationPath()
                        }
                    }
                    .environment(\.neoifyNavigate) { destination in
                        navigateTo(destination)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: isViewingNowPlayingStage)
            .environment(\.neoifyNavigate) { destination in
                navigateTo(destination)
            }
            .environment(\.macCommandRouter, commandRouter)
        }
        .tint(accentColor)
        .environment(\.macCommandRouter, commandRouter)
        .actionFeedbackOverlay(session: session)
        .onChange(of: selection) { _, _ in
            detailPath = NavigationPath()
        }
        .onChange(of: focusNowPlayingTrigger) { _, _ in
            selection = .nowPlaying
            detailPath = NavigationPath()
        }
        .onChange(of: commandRouter.destinationRequestID) { _, _ in
            guard let target = commandRouter.requestedDestination else { return }
            selection = target
            detailPath = NavigationPath()
        }
        .onChange(of: commandRouter.createPlaylistTrigger) { _, _ in
            showCreatePlaylist = true
        }
        .onChange(of: commandRouter.openQueueTrigger) { _, _ in
            if !isViewingNowPlayingStage {
                showQueueSheet = true
            }
        }
        .onChange(of: commandRouter.openDevicesTrigger) { _, _ in
            if !isViewingNowPlayingStage {
                showDevicesSheet = true
            }
        }
        .onChange(of: commandRouter.toggleLyricsTrigger) { _, _ in
            if !isViewingNowPlayingStage {
                selection = .nowPlaying
                detailPath = NavigationPath()
            }
        }
        .sheet(isPresented: $showCreatePlaylist) {
            CreatePlaylistSheet(session: session) { created in
                selection = .playlist(created)
            }
        }
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView(session: session) { destination in
                showQueueSheet = false
                navigateTo(destination)
            }
            .frame(minWidth: 400, minHeight: 460)
        }
        .sheet(isPresented: $showDevicesSheet) {
            DevicePickerView(playerStore: session.playerStore, cloudSyncStore: session.cloudSyncStore, accentColor: accentColor)
                .frame(minWidth: 360, minHeight: 300)
        }
        .sheet(isPresented: $commandRouter.showShortcutsSheet) {
            KeyboardShortcutsSheet()
        }
        .onAppear {
            spacebarMonitor.start(
                isEnabled: { session.currentUser != nil && !commandRouter.showShortcutsSheet && !showCreatePlaylist },
                onSpacebar: {
                    Task { await session.playerStore.togglePlayPause() }
                }
            )
        }
        .onDisappear {
            spacebarMonitor.stop()
        }
        .frame(minWidth: 860, minHeight: 580)
        .task {
            if libraryStore.playlists.isEmpty {
                await libraryStore.loadPlaylists(reset: true)
            }
            if libraryStore.savedTracksTotal == nil {
                await libraryStore.loadSavedTracks(reset: true)
            }
        }
    }

    @ViewBuilder
    private var detailRootView: some View {
        switch selection {
        case .nowPlaying, .none:
            NowPlayingDetailView(session: session)
                .navigationTitle("现正播放")
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        case .search:
            SearchView(session: session) { playlist in
                detailPath.append(AppNavigationDestination.playlist(playlist))
            }
        case .archive:
            ListeningArchiveView(session: session)
        case .snapshots:
            SnapshotsOverviewView(session: session)
        case .aiAssistant:
            AIPlaylistBuilderView(session: session)
        case .likedSongs:
            LikedSongsDetailView(session: session)
        case .settings:
            SettingsView(session: session)
        case .playlist(let playlist):
            PlaylistDetailView(session: session, playlist: playlist)
        }
    }

    private func navigateTo(_ destination: AppNavigationDestination) {
        if selection == .settings {
            selection = .nowPlaying
            detailPath = NavigationPath()
        }
        detailPath.append(destination)
    }
}
#endif
