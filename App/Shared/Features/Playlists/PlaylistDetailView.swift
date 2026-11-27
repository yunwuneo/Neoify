import NeoifyCore
import SwiftUI

struct PlaylistDetailView: View {
    let session: AppSessionStore
    let playlist: SpotifyPlaylist

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.neoifyNavigate) private var navigate
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: playlist.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    private var resolvedPlaylist: SpotifyPlaylist {
        libraryStore.playlists.first(where: { $0.id == playlist.id }) ?? playlist
    }

    private var canEditPlaylist: Bool {
        resolvedPlaylist.canEdit(userID: session.currentUser?.id)
    }

    private var items: [SpotifyPlaylistItem] {
        libraryStore.playlistItemsByID[playlist.id] ?? []
    }

    private var isLoading: Bool {
        libraryStore.loadingPlaylistIDs.contains(playlist.id)
    }

    private var hasMore: Bool {
        libraryStore.playlistHasMoreByID[playlist.id] ?? false
    }

    private var loadError: LibraryStore.PlaylistItemsLoadError? {
        libraryStore.playlistLoadErrorByID[playlist.id]
    }

    private var metadataItems: [String] {
        var result: [String] = []
        if let owner = resolvedPlaylist.owner?.bestName {
            result.append(owner)
        }
        if let count = resolvedPlaylist.knownItemCount ?? (items.isEmpty ? nil : items.count) {
            result.append("\(count) 首曲目")
        }
        return result
    }

    var body: some View {
        List {
            EditorialHeroHeader(
                palette: palette,
                badge: "歌单",
                title: resolvedPlaylist.name,
                description: resolvedPlaylist.description,
                metadataItems: metadataItems
            ) {
                ArtworkView(url: resolvedPlaylist.artworkURL, cornerRadius: 18, placeholderSymbol: "music.note.list")
            } subtitle: {
                EmptyView()
            } actions: {
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        HeroPrimaryActionButton(
                            title: "播放",
                            systemImage: "play.fill",
                            accentColor: accentColor
                        ) {
                            Task { await playerStore.playContext(contextURI: playlist.uri) }
                        }

                        HeroSecondaryActionButton(
                            title: "随机播放",
                            systemImage: "shuffle",
                            accentColor: accentColor
                        ) {
                            HapticFeedbackManager.selection()
                            Task { await playerStore.playContextShuffled(contextURI: playlist.uri) }
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if isLoading && items.isEmpty {
                HStack {
                    Spacer()
                    ProgressView("正在加载曲目…")
                        .tint(accentColor)
                    Spacer()
                }
                .padding(.vertical, 36)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else if let loadError, items.isEmpty {
                loadErrorView(loadError)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 20)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "music.note")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text("该歌单暂无可播放曲目")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { index, entry in
                    if let track = entry.item {
                        trackRow(track: track, index: index)
                            .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .onAppear {
                                if index >= items.count - 5 && hasMore {
                                    Task {
                                        await libraryStore.loadMorePlaylistItems(playlistID: playlist.id)
                                    }
                                }
                            }
                    }
                }

                if hasMore {
                    HStack {
                        Spacer()
                        if isLoading {
                            ProgressView()
                                .tint(accentColor)
                        } else {
                            Button("加载更多曲目") {
                                Task { await libraryStore.loadMorePlaylistItems(playlistID: playlist.id) }
                            }
                            .buttonStyle(NeoifyPressScaleButtonStyle())
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .neoifyGlassPill(interactive: true)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 14)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(resolvedPlaylist.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    HapticFeedbackManager.selection()
                    navigate?(.playlistSnapshots(
                        playlistID: resolvedPlaylist.id,
                        playlistName: resolvedPlaylist.name
                    ))
                } label: {
                    Image(systemName: "externaldrive.badge.timemachine")
                }
                .help("歌单防丢快照与版本对比")
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
        .refreshable {
            await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true)
        }
        .task(id: playlist.id) {
            if items.isEmpty {
                await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true)
            }
        }
        .trackArtworkPalette(url: resolvedPlaylist.artworkURL, store: session.artworkPaletteStore)
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private func trackRow(track: SpotifyTrack, index: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)

        return TrackRowView(
            track: track,
            leadingStyle: .indexAndArtwork(index + 1),
            isCurrent: isCurrent,
            isPlaying: playerStore.isPlaying,
            isSaved: isSaved,
            accentColor: accentColor,
            onTap: {
                Task {
                    await playerStore.playContext(contextURI: playlist.uri, offsetURI: track.uri)
                }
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
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if canEditPlaylist {
                Button(role: .destructive) {
                    HapticFeedbackManager.warning()
                    Task {
                        _ = await session.removeTrack(track, from: resolvedPlaylist)
                    }
                } label: {
                    Label("移除", systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private func loadErrorView(_ error: LibraryStore.PlaylistItemsLoadError) -> some View {
        switch error {
        case .restrictedBySpotifyPolicy:
            VStack(spacing: 14) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)

                Text("无法读取他人歌单曲目明细")
                    .font(.headline)

                Text("受 Spotify 2026 开发者模式接口策略限制，仅歌单创建者或协作者可通过 Web API 拉取曲目列表；但你仍可直接远程播放整个歌单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)

                HeroPrimaryActionButton(
                    title: "直接播放该歌单",
                    systemImage: "play.fill",
                    accentColor: accentColor
                ) {
                    Task { await playerStore.playContext(contextURI: playlist.uri) }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
            .neoifyGlassCard(cornerRadius: 20)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(.orange)

                Text("曲目加载失败")
                    .font(.headline)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    HapticFeedbackManager.selection()
                    Task { await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true) }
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
        }
    }

    @ViewBuilder
    private func trackActionButtons(for track: SpotifyTrack, isSaved: Bool) -> some View {
        Button {
            Task {
                await playerStore.playContext(contextURI: playlist.uri, offsetURI: track.uri)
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

        if canEditPlaylist {
            Divider()
            Button(role: .destructive) {
                Task {
                    _ = await session.removeTrack(track, from: resolvedPlaylist)
                }
            } label: {
                Label("从此歌单移除", systemImage: "trash")
            }
        }
    }
}
