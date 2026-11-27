import NeoifyCore
import SwiftUI

struct SearchView: View {
    let session: AppSessionStore
    var onSelectPlaylist: ((SpotifyPlaylist) -> Void)? = nil

    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var playerStore: PlayerStore { session.playerStore }
    private var libraryStore: LibraryStore { session.libraryStore }

    var body: some View {
        @Bindable var searchStore = session.searchStore

        List {
            Section {
                Picker("筛选分类", selection: $searchStore.selectedFilter) {
                    ForEach(SearchStore.Filter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(Color.clear)
            }

            if let error = searchStore.lastErrorMessage {
                Section {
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
                        .font(.caption.weight(.medium))
                        .buttonStyle(.bordered)
                    }
                }
            }

            if searchStore.isSearching && !searchStore.hasSearched {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("正在搜索 Spotify…")
                        Spacer()
                    }
                    .padding(.vertical, 28)
                }
                .listRowBackground(Color.clear)
            } else if searchStore.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section {
                    ContentUnavailableView(
                        "搜索 Spotify 曲库",
                        systemImage: "magnifyingglass",
                        description: Text("输入歌名、艺人、专辑或歌单名称，直接点播、加入队列或收藏。")
                    )
                    .padding(.vertical, 24)
                }
                .listRowBackground(Color.clear)
            } else if searchStore.isEmptyResult && !searchStore.isSearching {
                Section {
                    ContentUnavailableView.search(text: searchStore.query)
                        .padding(.vertical, 24)
                }
                .listRowBackground(Color.clear)
            } else {
                if !searchStore.tracks.isEmpty && (searchStore.selectedFilter == .all || searchStore.selectedFilter == .tracks) {
                    Section("曲目（\(searchStore.tracks.count)）") {
                        ForEach(searchStore.tracks, id: \.stableID) { track in
                            trackRow(track)
                        }
                    }
                }

                if !searchStore.albums.isEmpty && (searchStore.selectedFilter == .all || searchStore.selectedFilter == .albums) {
                    Section("专辑（\(searchStore.albums.count)）") {
                        ForEach(searchStore.albums, id: \.stableID) { album in
                            albumRow(album)
                        }
                    }
                }

                if !searchStore.artists.isEmpty && (searchStore.selectedFilter == .all || searchStore.selectedFilter == .artists) {
                    Section("艺人（\(searchStore.artists.count)）") {
                        ForEach(searchStore.artists, id: \.stableID) { artist in
                            artistRow(artist)
                        }
                    }
                }

                if !searchStore.playlists.isEmpty && (searchStore.selectedFilter == .all || searchStore.selectedFilter == .playlists) {
                    Section("歌单（\(searchStore.playlists.count)）") {
                        ForEach(searchStore.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                }

                if searchStore.hasSearched {
                    Section {
                        Text("遵循 Spotify 2026 Development Mode 规范，每个分类单页最多展示 10 条结果。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .listRowBackground(Color.clear)
                }
            }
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

        return HStack(spacing: 12) {
            ArtworkView(url: track.artworkURL, cornerRadius: 6)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? .green : .primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(track.artistNames)
                    if !track.albumTitle.isEmpty {
                        Text("·")
                        Text(track.albumTitle)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await session.toggleTrackFavorite(uri: track.uri) }
            } label: {
                Image(systemName: isSaved ? "heart.fill" : "heart")
                    .font(.subheadline)
                    .foregroundStyle(isSaved ? .green : .secondary)
            }
            .buttonStyle(.plain)

            Menu {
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
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            ClipboardHelper.triggerSelectionHaptic()
            Task {
                await playerStore.playTracks(uris: allTrackURIs, offsetURI: track.uri)
            }
        }
        .contextMenu {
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

    @ViewBuilder
    private func albumRow(_ album: SpotifyAlbum) -> some View {
        let artistsText = album.artists?.map(\.name).joined(separator: ", ") ?? ""
        let content = HStack(spacing: 12) {
            ArtworkView(url: album.artworkURL, cornerRadius: 8, placeholderSymbol: "square.stack")
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(album.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if !artistsText.isEmpty {
                        Text(artistsText)
                    }
                    if let year = album.releaseYear {
                        if !artistsText.isEmpty {
                            Text("·")
                        }
                        Text(year)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let uri = album.resolvedURI {
                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task { await playerStore.playContext(contextURI: uri) }
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help("播放专辑")
            }
        }

        if album.navigableID != nil {
            NavigationLink(value: AppNavigationDestination.album(album)) {
                content
            }
            .contextMenu {
                if let uri = album.resolvedURI {
                    Button {
                        Task { await playerStore.playContext(contextURI: uri) }
                    } label: {
                        Label("播放专辑", systemImage: "play.fill")
                    }
                }
                if let navigate {
                    Button {
                        navigate(.album(album))
                    } label: {
                        Label("查看专辑详情", systemImage: "square.stack")
                    }
                }
            }
        } else {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    guard let uri = album.resolvedURI else { return }
                    ClipboardHelper.triggerSelectionHaptic()
                    Task { await playerStore.playContext(contextURI: uri) }
                }
        }
    }

    @ViewBuilder
    private func artistRow(_ artist: SpotifyArtist) -> some View {
        let content = HStack(spacing: 12) {
            ArtworkView(url: artist.artworkURL, cornerRadius: 24, placeholderSymbol: "person.fill")
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text("艺人")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let uri = artist.resolvedURI {
                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task { await playerStore.playContext(contextURI: uri) }
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help("播放艺人")
            }
        }

        if artist.navigableID != nil {
            NavigationLink(value: AppNavigationDestination.artist(artist)) {
                content
            }
            .contextMenu {
                if let uri = artist.resolvedURI {
                    Button {
                        Task { await playerStore.playContext(contextURI: uri) }
                    } label: {
                        Label("播放艺人", systemImage: "play.fill")
                    }
                }
                if let navigate {
                    Button {
                        navigate(.artist(artist))
                    } label: {
                        Label("查看艺人详情", systemImage: "person.wave.2")
                    }
                }
            }
        } else {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    guard let uri = artist.resolvedURI else { return }
                    ClipboardHelper.triggerSelectionHaptic()
                    Task { await playerStore.playContext(contextURI: uri) }
                }
        }
    }

    @ViewBuilder
    private func playlistRow(_ playlist: SpotifyPlaylist) -> some View {
        if let onSelectPlaylist {
            HStack(spacing: 12) {
                PlaylistRowView(playlist: playlist)
                Spacer(minLength: 8)
                Button {
                    Task { await playerStore.playContext(contextURI: playlist.uri) }
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help("播放歌单")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                onSelectPlaylist(playlist)
            }
        } else {
            NavigationLink(value: AppNavigationDestination.playlist(playlist)) {
                PlaylistRowView(playlist: playlist)
            }
            .contextMenu {
                Button {
                    Task { await playerStore.playContext(contextURI: playlist.uri) }
                } label: {
                    Label("播放歌单", systemImage: "play.fill")
                }
            }
        }
    }
}
