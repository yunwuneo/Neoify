import NeoifyCore
import SwiftUI

struct LikedSongsDetailView: View {
    let session: AppSessionStore

    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var libraryStore: LibraryStore { session.libraryStore }
    private var playerStore: PlayerStore { session.playerStore }

    private var entries: [SpotifySavedTrack] {
        libraryStore.savedTracks
    }

    private var allLoadedURIs: [String] {
        entries.map(\.track.uri)
    }

    var body: some View {
        List {
            Section {
                headerView
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section {
                if libraryStore.isLoadingSavedTracks && entries.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在加载我点赞的歌曲…")
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if entries.isEmpty {
                    Text("你还没有点赞的歌曲")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        trackRow(track: entry.track, index: index)
                            .onAppear {
                                Task {
                                    await libraryStore.loadMoreSavedTracksIfNeeded(currentIndex: index)
                                }
                            }
                    }

                    if libraryStore.hasMoreSavedTracks {
                        HStack {
                            Spacer()
                            if libraryStore.isLoadingSavedTracks {
                                ProgressView()
                            } else {
                                Button("加载更多") {
                                    Task { await libraryStore.loadSavedTracks(reset: false) }
                                }
                                .buttonStyle(.bordered)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
            } header: {
                Text("已加载 \(entries.count) 首" + (libraryStore.savedTracksTotal.map { " / 共 \($0) 首" } ?? ""))
            }
        }
        .navigationTitle("我点赞的歌曲")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await libraryStore.loadSavedTracks(reset: true)
        }
        .task {
            if entries.isEmpty {
                await libraryStore.loadSavedTracks(reset: true)
            }
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private var headerView: some View {
        HStack(spacing: 16) {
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
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 108, height: 108)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .indigo.opacity(0.28), radius: 12, y: 6)

            VStack(alignment: .leading, spacing: 8) {
                Text("我点赞的歌曲")
                    .font(.title2.bold())

                Text("\(libraryStore.savedTracksTotal ?? entries.count) 首已收藏曲目")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task {
                        await playerStore.playTracks(uris: allLoadedURIs)
                    }
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)
                .disabled(entries.isEmpty)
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

            Menu {
                likedTrackActionButtons(for: track)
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
                await playerStore.playTracks(
                    uris: allLoadedURIs,
                    offsetURI: track.uri
                )
            }
        }
        .contextMenu {
            likedTrackActionButtons(for: track)
        }
    }

    @ViewBuilder
    private func likedTrackActionButtons(for track: SpotifyTrack) -> some View {
        Button {
            Task {
                await playerStore.playTracks(uris: allLoadedURIs, offsetURI: track.uri)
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
            Label("取消点赞", systemImage: "heart.slash")
        }

        TrackCatalogMenuItems(track: track)
    }
}
