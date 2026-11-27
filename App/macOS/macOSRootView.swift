#if os(macOS)
import NeoifyCore
import SwiftUI

enum MacSidebarDestination: Hashable {
    case nowPlaying
    case search
    case likedSongs
    case settings
    case playlist(SpotifyPlaylist)
}

struct macOSRootView: View {
    let session: AppSessionStore
    @Binding var focusNowPlayingTrigger: Int

    @State private var selection: MacSidebarDestination? = .nowPlaying
    @State private var detailPath = NavigationPath()
    @State private var showCreatePlaylist = false

    private var libraryStore: LibraryStore { session.libraryStore }

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(selection: $selection) {
                    Section("控制中心") {
                        Label("现正播放", systemImage: "play.circle.fill")
                            .tag(MacSidebarDestination.nowPlaying)
                        Label("搜索", systemImage: "magnifyingglass")
                            .tag(MacSidebarDestination.search)
                        Label("设置", systemImage: "gearshape.fill")
                            .tag(MacSidebarDestination.settings)
                    }

                    Section("音乐库") {
                        LikedSongsRowView(count: libraryStore.savedTracksTotal)
                            .tag(MacSidebarDestination.likedSongs)
                    }

                    Section("我的歌单") {
                        if libraryStore.isLoadingPlaylists && libraryStore.playlists.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            ForEach(libraryStore.playlists) { playlist in
                                PlaylistRowView(playlist: playlist)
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
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            showCreatePlaylist = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .help("新建歌单")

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
                .environment(\.neoifyNavigate) { destination in
                    navigateTo(destination)
                }
            }

            MiniPlayerBar(session: session) {
                selection = .nowPlaying
                detailPath = NavigationPath()
            }
            .environment(\.neoifyNavigate) { destination in
                navigateTo(destination)
            }
        }
        .actionFeedbackOverlay(session: session)
        .onChange(of: selection) { _, _ in
            detailPath = NavigationPath()
        }
        .onChange(of: focusNowPlayingTrigger) { _, _ in
            selection = .nowPlaying
            detailPath = NavigationPath()
        }
        .sheet(isPresented: $showCreatePlaylist) {
            CreatePlaylistSheet(session: session) { created in
                selection = .playlist(created)
            }
        }
        .frame(minWidth: 820, minHeight: 540)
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
        case .search:
            SearchView(session: session) { playlist in
                detailPath.append(AppNavigationDestination.playlist(playlist))
            }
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
