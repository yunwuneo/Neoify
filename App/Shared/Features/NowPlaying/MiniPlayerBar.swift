import NeoifyCore
import SwiftUI

struct MiniPlayerBar: View {
    let session: AppSessionStore
    var onExpand: (() -> Void)? = nil

    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var accessoryPlacement
    #endif
    @Environment(\.neoifyNavigate) private var navigate

    @State private var showDevices = false
    @State private var showQueue = false
    @State private var showLyrics = false

    private var playerStore: PlayerStore { session.playerStore }

    var body: some View {
        #if os(macOS)
        macOSDesktopBar
        #else
        iOSFloatingBar
        #endif
    }

    #if os(iOS)
    private var iOSFloatingBar: some View {
        let isInline = accessoryPlacement == .inline

        return HStack(spacing: isInline ? 8 : 10) {
            ArtworkView(url: playerStore.currentTrack?.artworkURL, cornerRadius: isInline ? 6 : 8)
                .frame(width: isInline ? 28 : 36, height: isInline ? 28 : 36)

            VStack(alignment: .leading, spacing: 1) {
                Text(playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"))
                    .font(isInline ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1)
                if !isInline {
                    Text(playerStore.currentTrack?.artistNames ?? (playerStore.activeDevice?.name ?? "点按查看设备"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                onExpand?()
            }

            if !isInline, playerStore.currentTrack != nil {
                Button {
                    ClipboardHelper.triggerSelectionHaptic()
                    Task { await session.toggleCurrentTrackFavorite() }
                } label: {
                    Image(systemName: (playerStore.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                        .font(.subheadline)
                        .foregroundStyle((playerStore.isCurrentTrackSaved ?? false) ? .green : .secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.togglePlayPause() }
            } label: {
                Image(systemName: playerStore.isPlaying ? "pause.fill" : "play.fill")
                    .font(isInline ? .subheadline : .body.weight(.semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.skipToNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(isInline ? .caption : .subheadline)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, isInline ? 10 : 14)
        .padding(.vertical, isInline ? 4 : 6)
    }
    #endif

    #if os(macOS)
    private var macOSDesktopBar: some View {
        HStack(spacing: 16) {
            // Left: Track info
            HStack(spacing: 10) {
                ArtworkView(url: playerStore.currentTrack?.artworkURL, cornerRadius: 8)
                    .frame(width: 48, height: 48)
                    .onTapGesture { onExpand?() }

                VStack(alignment: .leading, spacing: 2) {
                    Text(playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(playerStore.currentTrack?.artistNames ?? "请在 Spotify 启动设备")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if playerStore.currentTrack != nil {
                    Button {
                        Task { await session.toggleCurrentTrackFavorite() }
                    } label: {
                        Image(systemName: (playerStore.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                            .foregroundStyle((playerStore.isCurrentTrackSaved ?? false) ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("收藏 / 取消收藏")
                }
            }
            .frame(minWidth: 200, maxWidth: 260, alignment: .leading)

            // Center: Transport + Scrubber
            VStack(spacing: 4) {
                HStack(spacing: 18) {
                    Button {
                        Task { await playerStore.toggleShuffle() }
                    } label: {
                        Image(systemName: "shuffle")
                            .foregroundStyle(playerStore.shuffleEnabled ? .green : .secondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await playerStore.skipToPrevious() }
                    } label: {
                        Image(systemName: "backward.fill")
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await playerStore.togglePlayPause() }
                    } label: {
                        Image(systemName: playerStore.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title)
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await playerStore.skipToNext() }
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await playerStore.cycleRepeatMode() }
                    } label: {
                        Image(systemName: playerStore.repeatMode == .track ? "repeat.1" : "repeat")
                            .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : Color.green)
                    }
                    .buttonStyle(.plain)
                }

                ProgressScrubberView(playerStore: playerStore, compact: true)
            }
            .frame(maxWidth: 460)

            // Right: Lyrics, Queue, Devices, Volume
            HStack(spacing: 12) {
                Button {
                    showLyrics.toggle()
                } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .foregroundStyle(showLyrics ? .green : .primary)
                }
                .buttonStyle(.plain)
                .help("同步歌词")
                .disabled(playerStore.currentTrack == nil)
                .popover(isPresented: $showLyrics) {
                    LyricsView(session: session, compact: true)
                        .frame(width: 340, height: 420)
                }

                Button {
                    showQueue.toggle()
                } label: {
                    Image(systemName: "list.bullet")
                }
                .buttonStyle(.plain)
                .help("播放队列")
                .popover(isPresented: $showQueue) {
                    QueueSheetView(session: session) { destination in
                        showQueue = false
                        navigate?(destination)
                    }
                    .frame(width: 340, height: 420)
                }

                Button {
                    showDevices.toggle()
                } label: {
                    Image(systemName: "hifispeaker.fill")
                        .foregroundStyle(playerStore.activeDevice != nil ? .green : .secondary)
                }
                .buttonStyle(.plain)
                .help(playerStore.activeDevice?.name ?? "切换播放设备")
                .popover(isPresented: $showDevices) {
                    DevicePickerView(playerStore: playerStore)
                        .frame(width: 310)
                }

                if playerStore.canAdjustVolume {
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { Double(playerStore.volumePercent) },
                                set: { playerStore.setVolumeDebounced(Int($0.rounded())) }
                            ),
                            in: 0 ... 100
                        )
                        .frame(width: 90)
                        .tint(.green)
                    }
                }
            }
            .frame(minWidth: 180, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }
    #endif
}
