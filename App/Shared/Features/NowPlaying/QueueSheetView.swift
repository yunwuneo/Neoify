import NeoifyCore
import SwiftUI

struct QueueSheetView: View {
    let session: AppSessionStore
    var embedded: Bool = false
    var accentColor: Color = .green
    var onNavigate: ((AppNavigationDestination) -> Void)? = nil

    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var playerStore: PlayerStore { session.playerStore }
    private var libraryStore: LibraryStore { session.libraryStore }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embedded {
                HStack {
                    Label("播放队列", systemImage: "list.bullet.rectangle")
                        .font(.headline)
                    Spacer()
                    Button {
                        HapticFeedbackManager.selection()
                        Task { await playerStore.refreshQueue() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .help("刷新播放队列")
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 10)
            }

            if let queue = playerStore.queue {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if let current = queue.currentlyPlaying ?? playerStore.currentTrack {
                            sectionTitle("正在播放")
                            queueTrackRow(current, isCurrent: true)
                                .padding(.bottom, 10)
                        }

                        HStack {
                            sectionTitle("接下来播放 · \(queue.queue.count)")
                            Spacer()
                            if embedded {
                                Button {
                                    HapticFeedbackManager.selection()
                                    Task { await playerStore.refreshQueue() }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(NeoifyPressScaleButtonStyle())
                                .help("刷新队列")
                            }
                        }

                        if queue.queue.isEmpty {
                            Text("当前待播队列为空，在任意歌曲菜单中选择「添加到待播队列」即可排队。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 12)
                        } else {
                            ForEach(Array(queue.queue.enumerated()), id: \.offset) { _, track in
                                queueTrackRow(track, isCurrent: false)
                            }
                        }
                    }
                    .padding(.horizontal, embedded ? 14 : 14)
                    .padding(.vertical, embedded ? 12 : 6)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.75))
                    Text("暂无播放队列")
                        .font(.headline)
                    Text("在任意 Spotify Connect 设备开始播放后即可实时预览待播队列。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 260)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            }
        }
        .task {
            await playerStore.refreshQueue()
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 2)
    }

    private func queueTrackRow(_ track: SpotifyTrack, isCurrent: Bool) -> some View {
        let isSaved = libraryStore.isSaved(uri: track.uri)

        return HStack(spacing: 12) {
            ArtworkView(url: track.artworkURL, cornerRadius: 8)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    if isCurrent {
                        PlayingEqualizerView(isPlaying: playerStore.isPlaying, tint: accentColor, barWidth: 2, maxHeight: 10)
                    }
                    Text(track.name)
                        .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? accentColor : .primary)
                        .lineLimit(1)
                }
                Text(track.artistNames)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(PlaybackTimeFormatter.format(milliseconds: track.effectiveDurationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Menu {
                queueMenuItems(for: track, isSaved: isSaved)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCurrent ? accentColor.opacity(0.11) : Color.clear)
        )
        .neoifyHoverRow(cornerRadius: 12)
        .contentShape(Rectangle())
        .contextMenu {
            queueMenuItems(for: track, isSaved: isSaved)
        }
    }

    @ViewBuilder
    private func queueMenuItems(for track: SpotifyTrack, isSaved: Bool) -> some View {
        Button {
            Task { await session.addTrackToQueue(track) }
        } label: {
            Label("再次添加到队列", systemImage: "text.badge.plus")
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

        TrackCatalogMenuItems(track: track, onNavigate: onNavigate)
    }
}
