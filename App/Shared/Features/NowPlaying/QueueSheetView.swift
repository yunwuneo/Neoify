import NeoifyCore
import SwiftUI

struct QueueSheetView: View {
    let playerStore: PlayerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("播放队列", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await playerStore.refreshQueue() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            if let queue = playerStore.queue {
                List {
                    if let current = queue.currentlyPlaying ?? playerStore.currentTrack {
                        Section("正在播放") {
                            trackRow(current, isCurrent: true)
                        }
                    }

                    Section("接下来播放（\(queue.queue.count)）") {
                        if queue.queue.isEmpty {
                            Text("当前待播队列为空")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(queue.queue.enumerated()), id: \.offset) { _, track in
                                trackRow(track, isCurrent: false)
                            }
                        }
                    }
                }
                #if os(iOS)
                .listStyle(.insetGrouped)
                #else
                .listStyle(.inset)
                #endif
            } else {
                ContentUnavailableView(
                    "暂无播放队列",
                    systemImage: "music.note.list",
                    description: Text("开始在任意 Spotify Connect 设备上播放后即可预览待播队列。")
                )
            }
        }
        .task {
            await playerStore.refreshQueue()
        }
    }

    private func trackRow(_ track: SpotifyTrack, isCurrent: Bool) -> some View {
        HStack(spacing: 12) {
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

            Spacer()

            Text(PlaybackTimeFormatter.format(milliseconds: track.effectiveDurationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
