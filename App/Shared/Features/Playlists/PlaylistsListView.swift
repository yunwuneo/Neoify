import NeoifyCore
import SwiftUI

struct PlaylistsListView: View {
    private enum SortMode: String, CaseIterable, Identifiable {
        case original = "默认排序"
        case alphabetical = "按名称"
        case mostTracks = "曲目最多"
        case editableOnly = "仅可编辑"

        var id: String { rawValue }
    }

    let session: AppSessionStore

    @AppStorage(NeoifyPreferencesKey.libraryGridLayout) private var isGridLayout = true
    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate

    @State private var showCreatePlaylist = false
    @State private var sortMode: SortMode = .original

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var accentColor: Color {
        session.artworkPaletteStore
            .palette(for: playerStore.currentTrack?.artworkURL)
            .resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var displayedPlaylists: [SpotifyPlaylist] {
        let base: [SpotifyPlaylist]
        if sortMode == .editableOnly {
            base = libraryStore.editablePlaylists(for: session.currentUser?.id)
        } else {
            base = libraryStore.playlists
        }

        switch sortMode {
        case .original, .editableOnly:
            return base
        case .alphabetical:
            return base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .mostTracks:
            return base.sorted { ($0.knownItemCount ?? 0) > ($1.knownItemCount ?? 0) }
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 152, maximum: 220), spacing: 16)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                likedSongsHeroCard
                backendEnhancementShortcuts

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(sectionHeaderTitle)
                            .font(.title3.weight(.bold))
                        Spacer()
                        if sortMode != .original {
                            Button {
                                HapticFeedbackManager.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    sortMode = .original
                                }
                            } label: {
                                Label(sortMode.rawValue, systemImage: "xmark.circle.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle())
                            .neoifyGlassPill(tint: accentColor.opacity(0.14), interactive: true)
                        }
                    }

                    if libraryStore.isLoadingPlaylists && libraryStore.playlists.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(accentColor)
                            Text("正在加载音乐库…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else if displayedPlaylists.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(sortMode == .editableOnly ? "暂无可编辑的歌单" : "暂无歌单")
                                .font(.headline)
                            Text(sortMode == .editableOnly ? "你可以新建一个属于自己的 Spotify 歌单。" : "下拉刷新或点击右上角新建歌单。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                    } else if isGridLayout {
                        playlistsGridView
                    } else {
                        playlistsListRows
                    }

                    if libraryStore.hasMorePlaylists && sortMode == .original {
                        HStack {
                            Spacer()
                            ProgressView()
                                .tint(accentColor)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .refreshable {
            async let playlistsTask: Void = libraryStore.loadPlaylists(reset: true)
            async let savedTask: Void = libraryStore.loadSavedTracks(reset: true)
            _ = await (playlistsTask, savedTask)
        }
        .navigationTitle("音乐库")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("排序与筛选", selection: $sortMode) {
                        ForEach(SortMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                } label: {
                    Image(systemName: sortMode == .original ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .help("排序与筛选歌单")

                Button {
                    HapticFeedbackManager.selection()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        isGridLayout.toggle()
                    }
                } label: {
                    Image(systemName: isGridLayout ? "list.bullet" : "square.grid.2x2")
                }
                .help(isGridLayout ? "切换为列表视图" : "切换为封面网格视图")

                Button {
                    HapticFeedbackManager.selection()
                    showCreatePlaylist = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建歌单")
            }
        }
        .sheet(isPresented: $showCreatePlaylist) {
            CreatePlaylistSheet(session: session)
        }
        .task {
            if libraryStore.playlists.isEmpty {
                await libraryStore.loadPlaylists(reset: true)
            }
            if libraryStore.savedTracksTotal == nil {
                await libraryStore.loadSavedTracks(reset: true)
            }
        }
    }

    private var backendEnhancementShortcuts: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    HapticFeedbackManager.selection()
                    navigate?(.listeningArchive)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("听歌档案")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(session.backendSession.isSignedIn ? "统计与热力图" : "登录后端开启")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.06))
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())

                Button {
                    HapticFeedbackManager.selection()
                    navigate?(.snapshotsOverview)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "externaldrive.badge.timemachine")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("歌单快照")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("防丢备份与 Diff")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.06))
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
            }

            Button {
                HapticFeedbackManager.selection()
                navigate?(.aiPlaylistBuilder)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 音乐助手 · 自然语言建单")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("结合个人听歌档案智能策展并一键创建到 Spotify")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.08))
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
        }
    }

    private var sectionHeaderTitle: String {
        let count = displayedPlaylists.count
        return count > 0 ? "我的歌单（\(count)）" : "我的歌单"
    }

    private var likedSongsHeroCard: some View {
        ZStack(alignment: .trailing) {
            NavigationLink(value: AppNavigationDestination.likedSongs) {
                HStack(spacing: 16) {
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color.indigo,
                                Color.purple.opacity(0.88),
                                Color.teal.opacity(0.80)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "heart.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Color.indigo.opacity(0.36), radius: 12, y: 6)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("我点赞的歌曲")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(likedSubtitleText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 52)
                }
                .padding(14)
                .background {
                    LinearGradient(
                        colors: [
                            Color.indigo.opacity(colorScheme == .dark ? 0.26 : 0.14),
                            Color.purple.opacity(colorScheme == .dark ? 0.16 : 0.08),
                            Color.teal.opacity(colorScheme == .dark ? 0.14 : 0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(colorScheme == .dark ? 0.12 : 0.35), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)

            // Quick-play button for Liked Songs
            if !libraryStore.savedTracks.isEmpty {
                Button {
                    HapticFeedbackManager.playPause(willPlay: true)
                    let uris = libraryStore.savedTracks.map(\.track.uri)
                    Task { await playerStore.playTracks(uris: uris) }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .offset(x: 1)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassCircle(tint: Color.indigo.opacity(0.34), interactive: true)
                .padding(.trailing, 14)
                .help("播放我点赞的歌曲")
            }
        }
    }

    private var likedSubtitleText: String {
        if let count = libraryStore.savedTracksTotal {
            return "\(count) 首已收藏曲目"
        }
        return "你点赞的 Spotify 曲目"
    }

    private var playlistsGridView: some View {
        LazyVGrid(columns: gridColumns, spacing: 18) {
            ForEach(displayedPlaylists) { playlist in
                playlistGridCard(playlist)
                    .onAppear {
                        Task {
                            await libraryStore.loadMorePlaylistsIfNeeded(currentPlaylistID: playlist.id)
                        }
                    }
            }
        }
    }

    private func playlistGridCard(_ playlist: SpotifyPlaylist) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                NavigationLink(value: AppNavigationDestination.playlist(playlist)) {
                    ArtworkView(url: playlist.artworkURL, cornerRadius: 16, placeholderSymbol: "music.note.list")
                        .aspectRatio(1, contentMode: .fit)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.12), radius: 12, y: 6)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.96, pressedOpacity: 0.94))

                Button {
                    HapticFeedbackManager.playPause(willPlay: true)
                    Task { await playerStore.playContext(contextURI: playlist.uri) }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .offset(x: 1)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyGlassCircle(tint: accentColor.opacity(0.28), interactive: true)
                .shadow(color: .black.opacity(0.24), radius: 8, y: 4)
                .padding(10)
                .help("播放歌单")
            }

            NavigationLink(value: AppNavigationDestination.playlist(playlist)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        if let count = playlist.knownItemCount {
                            Text("\(count) 首")
                        } else if let owner = playlist.owner?.bestName {
                            Text(owner)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button {
                Task { await playerStore.playContext(contextURI: playlist.uri) }
            } label: {
                Label("播放歌单", systemImage: "play.fill")
            }

            Button {
                Task { await playerStore.playContextShuffled(contextURI: playlist.uri) }
            } label: {
                Label("随机播放歌单", systemImage: "shuffle")
            }
        }
    }

    private var playlistsListRows: some View {
        LazyVStack(spacing: 4) {
            ForEach(displayedPlaylists) { playlist in
                HStack(spacing: 12) {
                    NavigationLink(value: AppNavigationDestination.playlist(playlist)) {
                        PlaylistRowView(playlist: playlist)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticFeedbackManager.playPause(willPlay: true)
                        Task { await playerStore.playContext(contextURI: playlist.uri) }
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassCircle(interactive: true)
                    .help("播放歌单")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .neoifyHoverRow(cornerRadius: 14)
                .onAppear {
                    Task {
                        await libraryStore.loadMorePlaylistsIfNeeded(currentPlaylistID: playlist.id)
                    }
                }
                .contextMenu {
                    Button {
                        Task { await playerStore.playContext(contextURI: playlist.uri) }
                    } label: {
                        Label("播放歌单", systemImage: "play.fill")
                    }

                    Button {
                        Task { await playerStore.playContextShuffled(contextURI: playlist.uri) }
                    } label: {
                        Label("随机播放歌单", systemImage: "shuffle")
                    }
                }
            }
        }
    }
}

struct LikedSongsRowView: View {
    let count: Int?
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 10 : 12) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color.indigo,
                        Color.purple.opacity(0.85),
                        Color.teal.opacity(0.75)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "heart.fill")
                    .font(compact ? .subheadline.weight(.semibold) : .title3.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: compact ? 32 : 46, height: compact ? 32 : 46)
            .clipShape(RoundedRectangle(cornerRadius: compact ? 7 : 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("我点赞的歌曲")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitleText: String {
        if let count {
            return "\(count) 首曲目"
        }
        return "你收藏的 Spotify 曲目"
    }
}

struct PlaylistRowView: View {
    let playlist: SpotifyPlaylist
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 10 : 12) {
            ArtworkView(
                url: playlist.artworkURL,
                cornerRadius: compact ? 7 : 10,
                placeholderSymbol: "music.note.list"
            )
            .frame(width: compact ? 32 : 50, height: compact ? 32 : 50)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(playlist.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if let owner = playlist.owner?.bestName {
                        Text(owner)
                    }
                    if let count = playlist.knownItemCount {
                        if playlist.owner?.bestName != nil {
                            Text("·")
                        }
                        Text("\(count) 首")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
