import NeoifyCore
import SwiftUI

struct PlaylistDetailView: View {
    let session: AppSessionStore
    let playlist: SpotifyPlaylist

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var items: [SpotifyPlaylistItem] {
        libraryStore.playlistItemsByID[playlist.id] ?? []
    }

    private var isLoading: Bool {
        libraryStore.loadingPlaylistIDs.contains(playlist.id)
    }

    private var hasMore: Bool {
        libraryStore.playlistHasMoreByID[playlist.id] ?? false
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
                Text("曲目列表（\(items.count)）")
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
                    if let owner = playlist.owner?.bestName {
                        Text(owner)
                    }
                    Text("·")
                    Text("\(playlist.itemCount) 首曲目")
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
        .contextMenu {
            Button {
                Task {
                    await playerStore.playContext(contextURI: playlist.uri, offsetURI: track.uri)
                }
            } label: {
                Label("立即播放", systemImage: "play.fill")
            }

            Button {
                Task { await playerStore.addTrackToQueue(uri: track.uri) }
            } label: {
                Label("添加到待播队列", systemImage: "text.badge.plus")
            }

            Button {
                Task { await session.toggleTrackFavorite(uri: track.uri) }
            } label: {
                Label(isSaved ? "取消收藏" : "收藏到音乐库", systemImage: isSaved ? "heart.slash" : "heart")
            }
        }
    }
}
