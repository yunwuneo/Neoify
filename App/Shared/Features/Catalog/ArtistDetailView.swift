import NeoifyCore
import SwiftUI

struct ArtistDetailView: View {
    enum ReleaseFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case albums = "专辑"
        case singles = "单曲 / EP"
        case others = "合辑"

        var id: String { rawValue }
    }

    let session: AppSessionStore
    let artist: SpotifyArtist

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate
    @State private var releaseFilter: ReleaseFilter = .all
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var catalogStore: CatalogStore { session.catalogStore }
    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: resolvedArtist.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var artistID: String {
        artist.navigableID ?? ""
    }

    private var resolvedArtist: SpotifyArtist {
        catalogStore.artistsByID[artistID] ?? artist
    }

    private var representativeTracks: [SpotifyTrack] {
        catalogStore.artistTracksByID[artistID] ?? []
    }

    private var allAlbums: [SpotifyAlbum] {
        catalogStore.artistAlbumsByID[artistID] ?? []
    }

    private var filteredAlbums: [SpotifyAlbum] {
        switch releaseFilter {
        case .all:
            return allAlbums
        case .albums:
            return allAlbums.filter { $0.albumType?.lowercased() == "album" }
        case .singles:
            return allAlbums.filter { $0.albumType?.lowercased() == "single" }
        case .others:
            return allAlbums.filter {
                let type = $0.albumType?.lowercased()
                return type != "album" && type != "single"
            }
        }
    }

    private var isLoading: Bool {
        catalogStore.loadingArtistIDs.contains(artistID)
    }

    private var isLoadingMoreAlbums: Bool {
        catalogStore.loadingArtistAlbumsIDs.contains(artistID)
    }

    private var hasMoreAlbums: Bool {
        catalogStore.artistAlbumsHasMoreByID[artistID] ?? false
    }

    private var loadError: String? {
        catalogStore.artistErrorByID[artistID]
    }

    private var artistURI: String? {
        resolvedArtist.resolvedURI
    }

    private var isArtistSaved: Bool {
        guard let artistURI else { return false }
        return libraryStore.isSaved(uri: artistURI)
    }

    private var metadataItems: [String] {
        var items: [String] = []
        if let followerCount = resolvedArtist.followers?.total, followerCount > 0 {
            items.append("\(Self.formatFollowerCount(followerCount)) 位关注者")
        }
        return items
    }

    private var albumGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 148, maximum: 200), spacing: 16)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                EditorialHeroHeader(
                    palette: palette,
                    badge: "艺人",
                    title: resolvedArtist.name,
                    description: nil,
                    metadataItems: metadataItems,
                    isCircularArtwork: true
                ) {
                    ArtworkView(url: resolvedArtist.artworkURL, cornerRadius: 104, placeholderSymbol: "person.fill")
                } subtitle: {
                    if let genres = resolvedArtist.genres, !genres.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(genres.prefix(3)), id: \.self) { genre in
                                Text(genre.capitalized)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .neoifyGlassPill(interactive: false)
                            }
                        }
                    }
                } actions: {
                    if let artistURI {
                        GlassEffectContainer(spacing: 12) {
                            HStack(spacing: 12) {
                                HeroPrimaryActionButton(
                                    title: "播放",
                                    systemImage: "play.fill",
                                    accentColor: accentColor
                                ) {
                                    Task { await playerStore.playContext(contextURI: artistURI) }
                                }

                                HeroSecondaryActionButton(
                                    title: isArtistSaved ? "已关注" : "关注",
                                    systemImage: isArtistSaved ? "heart.fill" : "heart",
                                    isActive: isArtistSaved,
                                    accentColor: accentColor
                                ) {
                                    HapticFeedbackManager.favorite(willSave: !isArtistSaved)
                                    Task {
                                        await session.toggleLibraryItemFavorite(
                                            uri: artistURI,
                                            displayName: resolvedArtist.name
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                if isLoading && representativeTracks.isEmpty && allAlbums.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在加载艺人资料与作品…")
                            .tint(accentColor)
                        Spacer()
                    }
                    .padding(.vertical, 36)
                } else if let loadError, representativeTracks.isEmpty && allAlbums.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        Text("艺人信息加载失败")
                            .font(.headline)
                        Text(loadError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            HapticFeedbackManager.selection()
                            Task { await loadArtistAndSyncSaved(forceReload: true) }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(NeoifyPressScaleButtonStyle())
                        .neoifyGlassPill(interactive: true)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .neoifyGlassCard(cornerRadius: 20)
                    .padding(.horizontal, 20)
                } else {
                    if !representativeTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("代表曲目")
                                    .font(.title3.weight(.bold))
                                Spacer()
                                Text("共 \(representativeTracks.count) 首")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 20)

                            LazyVStack(spacing: 2) {
                                ForEach(Array(representativeTracks.enumerated()), id: \.element.stableID) { index, track in
                                    trackRow(track: track, index: index)
                                        .padding(.horizontal, 12)
                                }
                            }

                            Text("遵循 Spotify 2026 开发者模式规范，代表曲目通过搜索接口匹配呈现。")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 20)
                                .padding(.top, 2)
                        }
                    }

                    // Discography Grid Section
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("专辑与单曲")
                                .font(.title3.weight(.bold))
                            Spacer()
                            if !allAlbums.isEmpty {
                                Text("\(allAlbums.count) 张")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 20)

                        if !allAlbums.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(ReleaseFilter.allCases) { filter in
                                        let isSelected = (releaseFilter == filter)
                                        Button {
                                            HapticFeedbackManager.selection()
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                                releaseFilter = filter
                                            }
                                        } label: {
                                            Text(filter.rawValue)
                                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                                .foregroundStyle(isSelected ? .primary : .secondary)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 7)
                                        }
                                        .buttonStyle(NeoifyPressScaleButtonStyle())
                                        .neoifyGlassPill(
                                            tint: isSelected ? accentColor.opacity(0.28) : nil,
                                            interactive: true
                                        )
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }

                        if filteredAlbums.isEmpty {
                            Text(allAlbums.isEmpty ? "暂无可展示专辑作品" : "当前分类下暂无已加载作品")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                        } else {
                            LazyVGrid(columns: albumGridColumns, spacing: 18) {
                                ForEach(filteredAlbums, id: \.stableID) { album in
                                    albumGridCard(album)
                                }
                            }
                            .padding(.horizontal, 20)
                        }

                        if hasMoreAlbums {
                            HStack {
                                Spacer()
                                if isLoadingMoreAlbums {
                                    ProgressView()
                                        .tint(accentColor)
                                } else {
                                    Button("加载更多作品") {
                                        HapticFeedbackManager.selection()
                                        Task { await catalogStore.loadMoreArtistAlbums(artistID: artistID) }
                                    }
                                    .buttonStyle(NeoifyPressScaleButtonStyle())
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .neoifyGlassPill(interactive: true)
                                }
                                Spacer()
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(.bottom, 28)
                }
            }
        }
        .navigationTitle(resolvedArtist.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .refreshable {
            await loadArtistAndSyncSaved(forceReload: true)
        }
        .task(id: artistID) {
            await loadArtistAndSyncSaved(forceReload: false)
        }
        .trackArtworkPalette(url: resolvedArtist.artworkURL, store: session.artworkPaletteStore)
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private func trackRow(track: SpotifyTrack, index: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)
        let allTrackURIs = representativeTracks.map(\.uri)

        return TrackRowView(
            track: track,
            leadingStyle: .indexAndArtwork(index + 1),
            subtitle: track.albumTitle.isEmpty ? track.artistNames : track.albumTitle,
            isCurrent: isCurrent,
            isPlaying: playerStore.isPlaying,
            isSaved: isSaved,
            accentColor: accentColor,
            onTap: {
                Task {
                    await playerStore.playTracks(uris: allTrackURIs, offsetURI: track.uri)
                }
            },
            onToggleFavorite: {
                Task { await session.toggleTrackFavorite(uri: track.uri) }
            }
        ) {
            trackActionButtons(for: track, allTrackURIs: allTrackURIs, isSaved: isSaved)
        }
    }

    @ViewBuilder
    private func trackActionButtons(for track: SpotifyTrack, allTrackURIs: [String], isSaved: Bool) -> some View {
        Button {
            Task {
                await playerStore.playTracks(uris: allTrackURIs, offsetURI: track.uri)
            }
        } label: {
            Label("立即播放", systemImage: "play.fill")
        }

        Button {
            Task { await session.addTrackToQueue(track) }
        } label: {
            Label("添加到待播队列", systemImage: "text.badge.plus")
        }

        Button {
            trackForAddToPlaylist = track
        } label: {
            Label("添加到歌单…", systemImage: "music.note.list")
        }

        Button {
            Task { await session.toggleTrackFavorite(uri: track.uri) }
        } label: {
            Label(isSaved ? "取消收藏" : "收藏到音乐库", systemImage: isSaved ? "heart.slash" : "heart")
        }

        TrackCatalogMenuItems(track: track, includeAlbum: true, includeArtist: false)
    }

    private func albumGridCard(_ album: SpotifyAlbum) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if album.navigableID != nil {
                        NavigationLink(value: AppNavigationDestination.album(album)) {
                            ArtworkView(url: album.artworkURL, cornerRadius: 14, placeholderSymbol: "square.stack")
                                .aspectRatio(1, contentMode: .fit)
                                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 10, y: 5)
                        }
                        .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.96, pressedOpacity: 0.94))
                    } else {
                        ArtworkView(url: album.artworkURL, cornerRadius: 14, placeholderSymbol: "square.stack")
                            .aspectRatio(1, contentMode: .fit)
                    }
                }

                if let uri = album.resolvedURI {
                    Button {
                        HapticFeedbackManager.playPause(willPlay: true)
                        Task { await playerStore.playContext(contextURI: uri) }
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .offset(x: 1)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassCircle(tint: accentColor.opacity(0.28), interactive: true)
                    .padding(8)
                    .help("播放专辑")
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(album.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    if let year = album.releaseYear {
                        Text(year)
                    }
                    if let typeLabel = album.localizedAlbumType {
                        if album.releaseYear != nil { Text("·") }
                        Text(typeLabel)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .contextMenu {
            if let uri = album.resolvedURI {
                Button {
                    Task { await playerStore.playContext(contextURI: uri) }
                } label: {
                    Label("播放专辑", systemImage: "play.fill")
                }
            }
            if album.navigableID != nil, let navigate {
                Button {
                    navigate(.album(album))
                } label: {
                    Label("查看专辑详情", systemImage: "square.stack")
                }
            }
        }
    }

    private func loadArtistAndSyncSaved(forceReload: Bool) async {
        guard !artistID.isEmpty else { return }
        let uris = await catalogStore.loadArtist(id: artistID, seedArtist: artist, forceReload: forceReload)
        if !uris.isEmpty {
            await libraryStore.refreshSavedStatus(for: uris)
        }
    }

    private static func formatFollowerCount(_ count: Int) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f 亿", Double(count) / 100_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.1f 万", Double(count) / 10_000.0)
        }
        return count.formatted()
    }
}
