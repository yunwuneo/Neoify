import NeoifyCore
import SwiftUI

struct AlbumDetailView: View {
    let session: AppSessionStore
    let album: SpotifyAlbum

    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var catalogStore: CatalogStore { session.catalogStore }
    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var albumID: String {
        album.navigableID ?? ""
    }

    private var detail: SpotifyAlbumDetail? {
        catalogStore.albumDetailsByID[albumID]
    }

    private var resolvedAlbum: SpotifyAlbum {
        detail?.asAlbum ?? album
    }

    private var tracks: [SpotifyTrack] {
        catalogStore.albumTracksByID[albumID] ?? []
    }

    private var isLoading: Bool {
        catalogStore.loadingAlbumIDs.contains(albumID)
    }

    private var hasMore: Bool {
        catalogStore.albumTracksHasMoreByID[albumID] ?? false
    }

    private var loadError: String? {
        catalogStore.albumErrorByID[albumID]
    }

    private var albumURI: String? {
        resolvedAlbum.resolvedURI
    }

    private var isAlbumSaved: Bool {
        guard let albumURI else { return false }
        return libraryStore.isSaved(uri: albumURI)
    }

    private var discNumbers: [Int] {
        let unique = Set(tracks.compactMap(\.discNumber)).sorted()
        return unique.count > 1 ? unique : []
    }

    private var totalDurationText: String? {
        let totalMs = tracks.reduce(0) { $0 + $1.effectiveDurationMs }
        guard totalMs > 0 else { return nil }
        let totalMinutes = totalMs / 60_000
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分钟"
        }
        return "\(max(1, totalMinutes)) 分钟"
    }

    var body: some View {
        List {
            Section {
                albumHeader
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            if isLoading && tracks.isEmpty {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("正在加载专辑曲目…")
                        Spacer()
                    }
                    .padding(.vertical, 24)
                }
            } else if let loadError, tracks.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        Text("专辑加载失败")
                            .font(.headline)
                        Text(loadError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Task { await loadAlbumAndSyncSaved(forceReload: true) }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else if tracks.isEmpty {
                Section("曲目列表") {
                    Text("该专辑暂无可展示曲目")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else if !discNumbers.isEmpty {
                ForEach(discNumbers, id: \.self) { disc in
                    Section("第 \(disc) 碟") {
                        let discTracks = tracks.filter { ($0.discNumber ?? 1) == disc }
                        ForEach(Array(discTracks.enumerated()), id: \.element.stableID) { index, track in
                            trackRow(track: track, fallbackNumber: index + 1)
                        }
                    }
                }
            } else {
                Section("曲目列表（\(tracks.count)）") {
                    ForEach(Array(tracks.enumerated()), id: \.element.stableID) { index, track in
                        trackRow(track: track, fallbackNumber: index + 1)
                            .onAppear {
                                if index >= tracks.count - 5 && hasMore {
                                    Task { await loadMoreAndSyncSaved() }
                                }
                            }
                    }

                    if hasMore {
                        loadMoreRow
                    }
                }
            }

            if let footerInfo = metadataFooterText, !footerInfo.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(footerInfo, id: \.self) { line in
                            Text(line)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(resolvedAlbum.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await loadAlbumAndSyncSaved(forceReload: true)
        }
        .task(id: albumID) {
            await loadAlbumAndSyncSaved(forceReload: false)
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private var albumHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            ArtworkView(url: resolvedAlbum.artworkURL, cornerRadius: 14, placeholderSymbol: "square.stack")
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 8) {
                if let typeLabel = resolvedAlbum.localizedAlbumType {
                    Text(typeLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.secondary.opacity(0.14), in: Capsule())
                }

                Text(resolvedAlbum.name)
                    .font(.title3.bold())
                    .lineLimit(2)

                if let artists = resolvedAlbum.artists, !artists.isEmpty {
                    artistLinksRow(artists: artists)
                }

                HStack(spacing: 6) {
                    if let year = resolvedAlbum.releaseYear {
                        Text(year)
                    }
                    if let trackCount = resolvedAlbum.totalTracks ?? (tracks.isEmpty ? nil : tracks.count) {
                        if resolvedAlbum.releaseYear != nil { Text("·") }
                        Text("\(trackCount) 首")
                    }
                    if let duration = totalDurationText {
                        Text("·")
                        Text(duration)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    if let albumURI {
                        Button {
                            ClipboardHelper.triggerSelectionHaptic()
                            Task {
                                await playerStore.playContext(contextURI: albumURI)
                            }
                        } label: {
                            Label("播放专辑", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .controlSize(.small)

                        Button {
                            ClipboardHelper.triggerSelectionHaptic()
                            Task {
                                await session.toggleLibraryItemFavorite(
                                    uri: albumURI,
                                    displayName: resolvedAlbum.name
                                )
                            }
                        } label: {
                            Label(
                                isAlbumSaved ? "已收藏" : "收藏",
                                systemImage: isAlbumSaved ? "heart.fill" : "heart"
                            )
                            .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(isAlbumSaved ? .green : .secondary)
                        .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func artistLinksRow(artists: [SpotifyArtist]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(artists.enumerated()), id: \.element.stableID) { index, artist in
                    if index > 0 {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    if artist.navigableID != nil, let navigate {
                        Button {
                            navigate(.artist(artist))
                        } label: {
                            HStack(spacing: 3) {
                                Text(artist.name)
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(artist.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func trackRow(track: SpotifyTrack, fallbackNumber: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)
        let number = track.trackNumber ?? fallbackNumber

        return HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(isCurrent ? .green : .secondary)
                .frame(width: 24, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.name)
                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? .green : .primary)
                        .lineLimit(1)

                    if track.explicit == true {
                        Text("E")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
                    }
                }

                Text(track.artistNames)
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

            Text(PlaybackTimeFormatter.format(milliseconds: track.effectiveDurationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)

            Menu {
                trackActionButtons(for: track, isSaved: isSaved)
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
            playTrack(track)
        }
        .contextMenu {
            trackActionButtons(for: track, isSaved: isSaved)
        }
    }

    @ViewBuilder
    private func trackActionButtons(for track: SpotifyTrack, isSaved: Bool) -> some View {
        Button {
            playTrack(track)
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

        TrackCatalogMenuItems(track: track, includeAlbum: false, includeArtist: true)
    }

    private var loadMoreRow: some View {
        HStack {
            Spacer()
            if isLoading {
                ProgressView()
            } else {
                Button("加载更多曲目") {
                    Task { await loadMoreAndSyncSaved() }
                }
                .buttonStyle(.bordered)
            }
            Spacer()
        }
        .padding(.vertical, 8)
    }

    private var metadataFooterText: [String]? {
        var lines: [String] = []
        if let releaseDate = resolvedAlbum.releaseDate, !releaseDate.isEmpty {
            lines.append("发行日期：\(releaseDate)")
        }
        if let label = detail?.label ?? resolvedAlbum.label, !label.isEmpty {
            lines.append("唱片公司：\(label)")
        }
        if let copyrights = detail?.copyrights {
            for copy in copyrights {
                if let text = copy.text, !text.isEmpty {
                    lines.append(text)
                }
            }
        }
        return lines.isEmpty ? nil : lines
    }

    private func playTrack(_ track: SpotifyTrack) {
        Task {
            if let albumURI {
                await playerStore.playContext(contextURI: albumURI, offsetURI: track.uri)
            } else {
                await playerStore.playTracks(uris: tracks.map(\.uri), offsetURI: track.uri)
            }
        }
    }

    private func loadAlbumAndSyncSaved(forceReload: Bool) async {
        guard !albumID.isEmpty else { return }
        let uris = await catalogStore.loadAlbum(id: albumID, forceReload: forceReload)
        if !uris.isEmpty {
            await libraryStore.refreshSavedStatus(for: uris)
        }
    }

    private func loadMoreAndSyncSaved() async {
        guard !albumID.isEmpty else { return }
        let newURIs = await catalogStore.loadMoreAlbumTracks(albumID: albumID)
        if !newURIs.isEmpty {
            await libraryStore.refreshSavedStatus(for: newURIs)
        }
    }
}
