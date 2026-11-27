import NeoifyCore
import SwiftUI

struct PlaylistDetailView: View {
    let session: AppSessionStore
    let playlist: SpotifyPlaylist

    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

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

    var body: some View {
        List {
            Section {
                playlistHeader
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section {
                if isLoading && items.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在加载曲目…")
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if let loadError, items.isEmpty {
                    loadErrorView(loadError)
                        .padding(.vertical, 16)
                } else if items.isEmpty {
                    Text("该歌单暂无可播放曲目")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, entry in
                        if let track = entry.item {
                            trackRow(track: track, index: index)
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
                            } else {
                                Button("加载更多") {
                                    Task { await libraryStore.loadMorePlaylistItems(playlistID: playlist.id) }
                                }
                                .buttonStyle(.bordered)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
            } header: {
                if loadError != nil && items.isEmpty {
                    Text("曲目列表")
                } else {
                    Text("曲目列表（\(items.count)）")
                }
            }
        }
        .navigationTitle(playlist.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true)
        }
        .task(id: playlist.id) {
            if items.isEmpty {
                await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true)
            }
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private var playlistHeader: some View {
        HStack(spacing: 16) {
            ArtworkView(url: playlist.artworkURL, cornerRadius: 14, placeholderSymbol: "music.note.list")
                .frame(width: 108, height: 108)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 8) {
                Text(playlist.name)
                    .font(.title2.bold())
                    .lineLimit(2)

                if let description = playlist.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 6) {
                    if let owner = resolvedPlaylist.owner?.bestName {
                        Text(owner)
                    }
                    if let count = resolvedPlaylist.knownItemCount {
                        Text("·")
                        Text("\(count) 首曲目")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task {
                        await playerStore.playContext(contextURI: playlist.uri)
                    }
                } label: {
                    Label("播放歌单", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func loadErrorView(_ error: LibraryStore.PlaylistItemsLoadError) -> some View {
        switch error {
        case .restrictedBySpotifyPolicy:
            VStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)

                Text("无法读取他人歌单曲目明细")
                    .font(.headline)

                Text("受 Spotify 2026 开发者模式接口策略限制，仅歌单创建者或协作者可通过 Web API 拉取歌单曲目列表；但你仍可直接远程播放整个歌单。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task {
                        await playerStore.playContext(contextURI: playlist.uri)
                    }
                } label: {
                    Label("直接播放该歌单", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity)
        case .failed(let message):
            VStack(spacing: 10) {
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
                    Task {
                        await libraryStore.loadPlaylistItems(playlistID: playlist.id, reset: true)
                    }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func trackRow(track: SpotifyTrack, index: Int) -> some View {
        let isCurrent = playerStore.currentTrack?.uri == track.uri
        let isSaved = libraryStore.isSaved(uri: track.uri)

        return HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(isCurrent ? .green : .secondary)
                .frame(width: 24, alignment: .trailing)

            ArtworkView(url: track.artworkURL, cornerRadius: 6)
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? .green : .primary)
                    .lineLimit(1)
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
            Task {
                await playerStore.playContext(
                    contextURI: playlist.uri,
                    offsetURI: track.uri
                )
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if canEditPlaylist {
                Button(role: .destructive) {
                    Task {
                        _ = await session.removeTrack(track, from: resolvedPlaylist)
                    }
                } label: {
                    Label("移除", systemImage: "trash")
                }
            }
        }
        .contextMenu {
            trackActionButtons(for: track, isSaved: isSaved)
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
