import NeoifyCore
import SwiftUI

struct AlbumDetailView: View {
    let session: AppSessionStore
    let album: SpotifyAlbum

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?
    @State private var showAIAlbumInsight = false

    private var catalogStore: CatalogStore { session.catalogStore }
    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: resolvedAlbum.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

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

    private var metadataItems: [String] {
        var items: [String] = []
        if let year = resolvedAlbum.releaseYear {
            items.append(year)
        }
        if let trackCount = resolvedAlbum.totalTracks ?? (tracks.isEmpty ? nil : tracks.count) {
            items.append("\(trackCount) 首")
        }
        if let duration = totalDurationText {
            items.append(duration)
        }
        return items
    }

    var body: some View {
        List {
            EditorialHeroHeader(
                palette: palette,
                badge: resolvedAlbum.localizedAlbumType ?? "专辑",
                title: resolvedAlbum.name,
                description: nil,
                metadataItems: metadataItems
            ) {
                ArtworkView(url: resolvedAlbum.artworkURL, cornerRadius: 18, placeholderSymbol: "square.stack")
            } subtitle: {
                if let artists = resolvedAlbum.artists, !artists.isEmpty {
                    artistLinksRow(artists: artists)
                }
            } actions: {
                if let albumURI {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            HeroPrimaryActionButton(
                                title: "播放",
                                systemImage: "play.fill",
                                accentColor: accentColor
                            ) {
                                Task { await playerStore.playContext(contextURI: albumURI) }
                            }

                            HeroSecondaryActionButton(
                                title: "随机",
                                systemImage: "shuffle",
                                accentColor: accentColor
                            ) {
                                HapticFeedbackManager.selection()
                                Task { await playerStore.playContextShuffled(contextURI: albumURI) }
                            }

                            Button {
                                HapticFeedbackManager.favorite(willSave: !isAlbumSaved)
                                Task {
                                    await session.toggleLibraryItemFavorite(
                                        uri: albumURI,
                                        displayName: resolvedAlbum.name
                                    )
                                }
                            } label: {
                                Image(systemName: isAlbumSaved ? "heart.fill" : "heart")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(isAlbumSaved ? accentColor : .primary)
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 42, height: 42)
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle())
                            .neoifyGlassCircle(tint: isAlbumSaved ? accentColor.opacity(0.20) : nil, interactive: true)
                            .neoifyHoverScale(1.06)
                            .help(isAlbumSaved ? "取消收藏专辑" : "收藏专辑")
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if isLoading && tracks.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("正在加载专辑曲目…")
                        .tint(accentColor)
                    Spacer()
                }
                .padding(.vertical, 36)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if let loadError, tracks.isEmpty {
                VStack(spacing: 12) {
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
                        HapticFeedbackManager.selection()
                        Task { await loadAlbumAndSyncSaved(forceReload: true) }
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
                .padding(.vertical, 16)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if tracks.isEmpty {
                Text("该专辑暂无可展示曲目")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if !discNumbers.isEmpty {
                ForEach(discNumbers, id: \.self) { disc in
                    Section {
                        let discTracks = tracks.filter { ($0.discNumber ?? 1) == disc }
                        ForEach(Array(discTracks.enumerated()), id: \.element.stableID) { index, track in
                            trackRow(track: track, fallbackNumber: index + 1)
                                .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } header: {
                        Label("第 \(disc) 碟", systemImage: "opticaldisc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 8)
                    }
                }
            } else {
                ForEach(Array(tracks.enumerated()), id: \.element.stableID) { index, track in
                    trackRow(track: track, fallbackNumber: index + 1)
                        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .onAppear {
                            if index >= tracks.count - 5 && hasMore {
                                Task { await loadMoreAndSyncSaved() }
                            }
                        }
                }

                if hasMore {
                    loadMoreRow
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }

            if let footerInfo = metadataFooterText, !footerInfo.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Divider()
                        .opacity(0.4)
                        .padding(.bottom, 8)
                    ForEach(footerInfo, id: \.self) { line in
                        Text(line)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(resolvedAlbum.name)
        .toolbar {
            if session.backendSession.isSignedIn, detail != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        HapticFeedbackManager.selection()
                        showAIAlbumInsight = true
                    } label: {
                        Image(systemName: "sparkles")
                    }
                    .help("AI 专辑背景与风格解读")
                }
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .refreshable {
            await loadAlbumAndSyncSaved(forceReload: true)
        }
        .task(id: albumID) {
            await loadAlbumAndSyncSaved(forceReload: false)
        }
        .trackArtworkPalette(url: resolvedAlbum.artworkURL, store: session.artworkPaletteStore)
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
        .sheet(isPresented: $showAIAlbumInsight) {
            if let detail {
                AIInsightSheetView(session: session, target: .album(detail))
            }
        }
    }

    @ViewBuilder
    private func artistLinksRow(artists: [SpotifyArtist]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(artists.enumerated()), id: \.element.stableID) { index, artist in
                if index > 0 {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                if artist.navigableID != nil, let navigate {
                    Button {
                        HapticFeedbackManager.selection()
                        navigate(.artist(artist))
                    } label: {
                        HStack(spacing: 3) {
                            Text(artist.name)
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(accentColor)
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

    private func trackRow(track: SpotifyTrack, fallbackNumber: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)
        let number = track.trackNumber ?? fallbackNumber

        return TrackRowView(
            track: track,
            leadingStyle: .index(number),
            isCurrent: isCurrent,
            isPlaying: playerStore.isPlaying,
            isSaved: isSaved,
            accentColor: accentColor,
            onTap: {
                playTrack(track)
            },
            onToggleFavorite: {
                Task { await session.toggleTrackFavorite(uri: track.uri) }
            }
        ) {
            trackActionButtons(for: track, isSaved: isSaved)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                HapticFeedbackManager.selection()
                Task { await session.addTrackToQueue(track) }
            } label: {
                Label("待播队列", systemImage: "text.badge.plus")
            }
            .tint(accentColor)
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
                    .tint(accentColor)
            } else {
                Button("加载更多曲目") {
                    Task { await loadMoreAndSyncSaved() }
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .neoifyGlassPill(interactive: true)
            }
            Spacer()
        }
        .padding(.vertical, 12)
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
