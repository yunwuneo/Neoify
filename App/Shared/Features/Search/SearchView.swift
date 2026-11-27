import NeoifyCore
import SwiftUI

struct SearchView: View {
    let session: AppSessionStore
    var onSelectPlaylist: ((SpotifyPlaylist) -> Void)? = nil

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var playerStore: PlayerStore { session.playerStore }
    private var libraryStore: LibraryStore { session.libraryStore }

    private var accentColor: Color {
        session.artworkPaletteStore
            .palette(for: playerStore.currentTrack?.artworkURL)
            .resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var cardGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 148, maximum: 200), spacing: 16)]
    }

    private var artistGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 108, maximum: 140), spacing: 16)]
    }

    var body: some View {
        @Bindable var searchStore = session.searchStore

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Sleek horizontal Liquid Glass filter chips
                filterChipsBar(selection: $searchStore.selectedFilter)

                if let error = searchStore.lastErrorMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("重试") {
                            Task { await performSearchAndSyncSaved() }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(NeoifyPressScaleButtonStyle())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .neoifyGlassPill(interactive: true)
                    }
                    .padding(14)
                    .neoifyGlassCard(cornerRadius: 16, tint: .orange.opacity(0.14))
                    .padding(.horizontal, 20)
                }

                if searchStore.isSearching && !searchStore.hasSearched {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(accentColor)
                        Text("正在搜索 Spotify 曲库…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                } else if searchStore.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    idleDiscoveryCanvas
                } else if searchStore.isEmptyResult && !searchStore.isSearching {
                    ContentUnavailableView.search(text: searchStore.query)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 56)
                } else {
                    searchResultsContent(searchStore: searchStore)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .navigationTitle("搜索")
        .searchable(
            text: $searchStore.query,
            prompt: "搜索曲目、专辑、艺人、歌单"
        )
        .onSubmit(of: .search) {
            Task { await performSearchAndSyncSaved() }
        }
        .onChange(of: searchStore.query) { _, _ in
            searchStore.scheduleSearch()
        }
        .onChange(of: searchStore.selectedFilter) { _, _ in
            if !searchStore.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await performSearchAndSyncSaved() }
            }
        }
        .onChange(of: searchStore.tracks) { _, newTracks in
            let uris = newTracks.map(\.uri)
            guard !uris.isEmpty else { return }
            Task { await libraryStore.refreshSavedStatus(for: uris) }
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private func filterChipsBar(selection: Binding<SearchStore.Filter>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchStore.Filter.allCases) { filter in
                    let isSelected = (selection.wrappedValue == filter)
                    Button {
                        HapticFeedbackManager.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            selection.wrappedValue = filter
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

    // MARK: - Idle Discovery State (Zero Extra API Calls)

    private var idleDiscoveryCanvas: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Current playing artist / album quick jump if available
            if let currentTrack = playerStore.currentTrack,
               (currentTrack.album?.navigableID != nil || currentTrack.artists?.first?.navigableID != nil) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("探索正在播放")
                        .font(.title3.weight(.bold))
                        .padding(.horizontal, 20)

                    HStack(spacing: 12) {
                        if let artist = currentTrack.artists?.first(where: { $0.navigableID != nil }) {
                            NavigationLink(value: AppNavigationDestination.artist(artist)) {
                                HStack(spacing: 10) {
                                    Image(systemName: "person.wave.2.fill")
                                        .foregroundStyle(accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("查看艺人")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text(artist.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(12)
                                .neoifyGlassCard(cornerRadius: 16, tint: accentColor.opacity(0.10), interactive: true)
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.97))
                        }

                        if let album = currentTrack.album, album.navigableID != nil {
                            NavigationLink(value: AppNavigationDestination.album(album)) {
                                HStack(spacing: 10) {
                                    ArtworkView(url: album.artworkURL, cornerRadius: 8)
                                        .frame(width: 34, height: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("查看专辑")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text(album.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(12)
                                .neoifyGlassCard(cornerRadius: 16, interactive: true)
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.97))
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            if !libraryStore.playlists.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("快速直达歌单")
                        .font(.title3.weight(.bold))
                        .padding(.horizontal, 20)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(Array(libraryStore.playlists.prefix(8))) { playlist in
                                playlistCard(playlist, width: 136)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
            }

            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(.secondary.opacity(0.7))
                Text("搜索 Spotify 全曲库")
                    .font(.headline)
                Text("输入歌名、艺人、专辑或歌单名称，直接点播、加入队列或浏览作品详情。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        }
    }

    // MARK: - Search Results Content

    @ViewBuilder
    private func searchResultsContent(searchStore: SearchStore) -> some View {
        let isAll = (searchStore.selectedFilter == .all)

        if !searchStore.tracks.isEmpty && (isAll || searchStore.selectedFilter == .tracks) {
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("曲目", count: searchStore.tracks.count)

                LazyVStack(spacing: 2) {
                    ForEach(searchStore.tracks, id: \.stableID) { track in
                        trackRow(track)
                            .padding(.horizontal, 12)
                    }
                }
            }
        }

        if !searchStore.artists.isEmpty && (isAll || searchStore.selectedFilter == .artists) {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("艺人", count: searchStore.artists.count)

                if isAll {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(searchStore.artists, id: \.stableID) { artist in
                                artistPortraitCard(artist)
                                    .frame(width: 104)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                } else {
                    LazyVGrid(columns: artistGridColumns, spacing: 18) {
                        ForEach(searchStore.artists, id: \.stableID) { artist in
                            artistPortraitCard(artist)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }

        if !searchStore.albums.isEmpty && (isAll || searchStore.selectedFilter == .albums) {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("专辑", count: searchStore.albums.count)

                if isAll {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(searchStore.albums, id: \.stableID) { album in
                                albumCard(album, width: 148)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                } else {
                    LazyVGrid(columns: cardGridColumns, spacing: 18) {
                        ForEach(searchStore.albums, id: \.stableID) { album in
                            albumCard(album, width: nil)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }

        if !searchStore.playlists.isEmpty && (isAll || searchStore.selectedFilter == .playlists) {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("歌单", count: searchStore.playlists.count)

                if isAll {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(searchStore.playlists) { playlist in
                                playlistCard(playlist, width: 148)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                } else {
                    LazyVGrid(columns: cardGridColumns, spacing: 18) {
                        ForEach(searchStore.playlists) { playlist in
                            playlistCard(playlist, width: nil)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }

        if searchStore.hasSearched {
            Text("遵循 Spotify 2026 Development Mode 规范，每个分类单页最多展示 10 条结果。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 20)
                .padding(.top, 4)
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.title3.weight(.bold))
            Spacer()
            Text("\(count) 项")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
    }

    private func performSearchAndSyncSaved() async {
        await session.searchStore.performSearch()
        let uris = session.searchStore.tracks.map(\.uri)
        if !uris.isEmpty {
            await libraryStore.refreshSavedStatus(for: uris)
        }
    }

    private func trackRow(_ track: SpotifyTrack) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)
        let allTrackURIs = session.searchStore.tracks.map(\.uri)
        let subtitle = track.albumTitle.isEmpty
            ? track.artistNames
            : "\(track.artistNames) · \(track.albumTitle)"

        return TrackRowView(
            track: track,
            leadingStyle: .artwork,
            subtitle: subtitle,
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

            TrackCatalogMenuItems(track: track)
        }
    }

    private func artistPortraitCard(_ artist: SpotifyArtist) -> some View {
        let cardContent = VStack(spacing: 8) {
            ArtworkView(url: artist.artworkURL, cornerRadius: 56, placeholderSymbol: "person.fill")
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 10, y: 5)

            Text(artist.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }

        return Group {
            if artist.navigableID != nil {
                NavigationLink(value: AppNavigationDestination.artist(artist)) {
                    cardContent
                }
                .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.95, pressedOpacity: 0.92))
            } else {
                cardContent
                    .onTapGesture {
                        guard let uri = artist.resolvedURI else { return }
                        HapticFeedbackManager.selection()
                        Task { await playerStore.playContext(contextURI: uri) }
                    }
            }
        }
        .contextMenu {
            if let uri = artist.resolvedURI {
                Button {
                    Task { await playerStore.playContext(contextURI: uri) }
                } label: {
                    Label("播放艺人", systemImage: "play.fill")
                }
            }
            if artist.navigableID != nil, let navigate {
                Button {
                    navigate(.artist(artist))
                } label: {
                    Label("查看艺人详情", systemImage: "person.wave.2")
                }
            }
        }
    }

    private func albumCard(_ album: SpotifyAlbum, width: CGFloat?) -> some View {
        let artistsText = album.artists?.map(\.name).joined(separator: ", ") ?? ""

        let cardBody = VStack(alignment: .leading, spacing: 8) {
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
                    if !artistsText.isEmpty {
                        Text(artistsText)
                    }
                    if let year = album.releaseYear {
                        if !artistsText.isEmpty { Text("·") }
                        Text(year)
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

        return Group {
            if let width {
                cardBody.frame(width: width)
            } else {
                cardBody
            }
        }
    }

    private func playlistCard(_ playlist: SpotifyPlaylist, width: CGFloat?) -> some View {
        let artworkLink: AnyView = {
            if let onSelectPlaylist {
                return AnyView(
                    Button {
                        HapticFeedbackManager.selection()
                        onSelectPlaylist(playlist)
                    } label: {
                        ArtworkView(url: playlist.artworkURL, cornerRadius: 14, placeholderSymbol: "music.note.list")
                            .aspectRatio(1, contentMode: .fit)
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 10, y: 5)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.96, pressedOpacity: 0.94))
                )
            } else {
                return AnyView(
                    NavigationLink(value: AppNavigationDestination.playlist(playlist)) {
                        ArtworkView(url: playlist.artworkURL, cornerRadius: 14, placeholderSymbol: "music.note.list")
                            .aspectRatio(1, contentMode: .fit)
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 10, y: 5)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.96, pressedOpacity: 0.94))
                )
            }
        }()

        let cardBody = VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                artworkLink

                Button {
                    HapticFeedbackManager.playPause(willPlay: true)
                    Task { await playerStore.playContext(contextURI: playlist.uri) }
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
                .help("播放歌单")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(playlist.owner?.bestName ?? "Spotify 歌单")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

        return Group {
            if let width {
                cardBody.frame(width: width)
            } else {
                cardBody
            }
        }
    }
}
