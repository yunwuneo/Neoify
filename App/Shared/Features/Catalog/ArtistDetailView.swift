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

    @Environment(\.neoifyNavigate) private var navigate
    @State private var releaseFilter: ReleaseFilter = .all
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var catalogStore: CatalogStore { session.catalogStore }
    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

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

    var body: some View {
        List {
            Section {
                artistHeader
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            if isLoading && representativeTracks.isEmpty && allAlbums.isEmpty {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("正在加载艺人资料与作品…")
                        Spacer()
                    }
                    .padding(.vertical, 24)
                }
            } else if let loadError, representativeTracks.isEmpty && allAlbums.isEmpty {
                Section {
                    VStack(spacing: 10) {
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
                            Task { await loadArtistAndSyncSaved(forceReload: true) }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else {
                if !representativeTracks.isEmpty {
                    Section {
                        ForEach(Array(representativeTracks.enumerated()), id: \.element.stableID) { index, track in
                            trackRow(track: track, index: index)
                        }
                    } header: {
                        Text("代表曲目（\(representativeTracks.count)）")
                    } footer: {
                        Text("遵循 Spotify 2026 开发者模式规范，代表曲目通过搜索接口匹配呈现。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Section {
                    if !allAlbums.isEmpty {
                        Picker("作品筛选", selection: $releaseFilter) {
                            ForEach(ReleaseFilter.allCases) { filter in
                                Text(filter.rawValue).tag(filter)
                            }
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                    }

                    if filteredAlbums.isEmpty {
                        Text(allAlbums.isEmpty ? "暂无可展示专辑作品" : "当前分类下暂无已加载作品")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredAlbums, id: \.stableID) { album in
                            albumRow(album)
                        }
                    }

                    if hasMoreAlbums {
                        HStack {
                            Spacer()
                            if isLoadingMoreAlbums {
                                ProgressView()
                            } else {
                                Button("加载更多作品") {
                                    Task { await catalogStore.loadMoreArtistAlbums(artistID: artistID) }
                                }
                                .buttonStyle(.bordered)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                } header: {
                    Text("专辑与单曲（\(allAlbums.count)）")
                }
            }
        }
        .navigationTitle(resolvedArtist.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await loadArtistAndSyncSaved(forceReload: true)
        }
        .task(id: artistID) {
            await loadArtistAndSyncSaved(forceReload: false)
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private var artistHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            ArtworkView(url: resolvedArtist.artworkURL, cornerRadius: 56, placeholderSymbol: "person.fill")
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 8) {
                Text(resolvedArtist.name)
                    .font(.title2.bold())
                    .lineLimit(2)

                if let followerCount = resolvedArtist.followers?.total, followerCount > 0 {
                    Text("\(Self.formatFollowerCount(followerCount)) 位关注者")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let genres = resolvedArtist.genres, !genres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(genres.prefix(3)), id: \.self) { genre in
                                Text(genre.capitalized)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.secondary.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    if let artistURI {
                        Button {
                            ClipboardHelper.triggerSelectionHaptic()
                            Task {
                                await playerStore.playContext(contextURI: artistURI)
                            }
                        } label: {
                            Label("播放艺人", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.small)

                        Button {
                            ClipboardHelper.triggerSelectionHaptic()
                            Task {
                                await session.toggleLibraryItemFavorite(
                                    uri: artistURI,
                                    displayName: resolvedArtist.name
                                )
                            }
                        } label: {
                            Label(
                                isArtistSaved ? "已关注" : "关注",
                                systemImage: isArtistSaved ? "heart.fill" : "heart"
                            )
                            .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(isArtistSaved ? .green : .secondary)
                        .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func trackRow(track: SpotifyTrack, index: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)
        let allTrackURIs = representativeTracks.map(\.uri)

        return HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(isCurrent ? .green : .secondary)
                .frame(width: 22, alignment: .trailing)

            ArtworkView(url: track.artworkURL, cornerRadius: 6)
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? .green : .primary)
                    .lineLimit(1)
                if !track.albumTitle.isEmpty {
                    Text(track.albumTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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

            Text(PlaybackTimeFormatter.format(milliseconds: track.effectiveDurationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)

            Menu {
                trackActionButtons(for: track, allTrackURIs: allTrackURIs, isSaved: isSaved)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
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

    @ViewBuilder
    private func albumRow(_ album: SpotifyAlbum) -> some View {
        let rowContent = HStack(spacing: 12) {
            ArtworkView(url: album.artworkURL, cornerRadius: 8, placeholderSymbol: "square.stack")
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(album.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if let typeLabel = album.localizedAlbumType {
                        Text(typeLabel)
                    }
                    if let year = album.releaseYear {
                        if album.localizedAlbumType != nil { Text("·") }
                        Text(year)
                    }
                    if let count = album.totalTracks {
                        Text("·")
                        Text("\(count) 首")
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
                rowContent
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
            rowContent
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
