import NeoifyCore
import SwiftUI

struct NowPlayingDetailView: View {
    let session: AppSessionStore

    @Environment(\.neoifyNavigate) private var navigate
    @State private var showDevices = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var trackForAddToPlaylist: SpotifyTrack?

    private var playerStore: PlayerStore { session.playerStore }

    var body: some View {
        Group {
            if showLyrics && !(playerStore.isNoActiveDevice && playerStore.currentTrack == nil) {
                lyricsLayout
            } else {
                standardLayout
            }
        }
        .sheet(isPresented: $showDevices) {
            DevicePickerView(playerStore: playerStore)
                .presentationDetents([.medium])
                #if os(macOS)
                .frame(minWidth: 340, minHeight: 280)
                #endif
        }
        .sheet(isPresented: $showQueue) {
            QueueSheetView(session: session) { destination in
                showQueue = false
                navigate?(destination)
            }
                .presentationDetents([.medium, .large])
                #if os(macOS)
                .frame(minWidth: 380, minHeight: 420)
                #endif
        }
        .sheet(item: $trackForAddToPlaylist) { track in
            AddToPlaylistSheet(session: session, track: track)
        }
    }

    private var standardLayout: some View {
        ScrollView {
            VStack(spacing: 22) {
                if playerStore.isRateLimited {
                    rateLimitBanner
                }

                if playerStore.isNoActiveDevice && playerStore.currentTrack == nil {
                    noActiveDeviceCard
                } else {
                    artworkAndMetadata
                    ProgressScrubberView(playerStore: playerStore)
                    transportControls
                    volumeControl
                    footerActions
                }

                if let error = playerStore.lastErrorMessage, !playerStore.isRateLimited {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("关闭") { playerStore.clearError() }
                            .font(.caption)
                    }
                    .padding(10)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(24)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
    }

    private var lyricsLayout: some View {
        VStack(spacing: 14) {
            if playerStore.isRateLimited {
                rateLimitBanner
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }

            // Compact header while viewing lyrics
            HStack(spacing: 12) {
                ArtworkView(url: playerStore.currentTrack?.artworkURL, cornerRadius: 10)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 2) {
                    Text(playerStore.currentTrack?.name ?? "未在播放")
                        .font(.headline)
                        .lineLimit(1)
                    Text(playerStore.currentTrack?.artistNames ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if let track = playerStore.currentTrack {
                    currentTrackActions(track: track, compact: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Divider()

            LyricsView(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            VStack(spacing: 14) {
                ProgressScrubberView(playerStore: playerStore, compact: true)
                transportControls
                footerActions
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
            .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var rateLimitBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hourglass")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Spotify API 配额冷却中")
                    .font(.caption.weight(.semibold))
                Text("为保护开发者配额已自动暂停轮询，约 \(playerStore.rateLimitRemainingSeconds) 秒后恢复。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var noActiveDeviceCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "hifispeaker.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("当前没有活跃的 Spotify 设备")
                .font(.title3.weight(.semibold))
            Text("Neoify 作为纯控制端依赖 Spotify Connect。请先在你的手机或电脑打开原版 Spotify App，或从下方选择在线设备激活。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !playerStore.devices.isEmpty {
                DevicePickerView(playerStore: playerStore)
                    .neoifyGlassCard()
            } else {
                Button {
                    Task { await playerStore.refreshPlaybackState(includeQueue: true) }
                } label: {
                    Label("重新检测设备", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }
        }
        .padding(.vertical, 28)
    }

    private var artworkAndMetadata: some View {
        VStack(spacing: 18) {
            ArtworkView(url: playerStore.currentTrack?.artworkURL, cornerRadius: 20)
                .frame(width: 260, height: 260)
                .shadow(color: .black.opacity(0.22), radius: 22, y: 12)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(playerStore.currentTrack?.name ?? "未在播放")
                        .font(.title3.weight(.bold))
                        .lineLimit(1)

                    artistMetadataLink

                    albumMetadataLink
                }
                Spacer()

                if let track = playerStore.currentTrack {
                    currentTrackActions(track: track, compact: false)
                }
            }
        }
    }

    @ViewBuilder
    private var artistMetadataLink: some View {
        let artists = (playerStore.currentTrack?.artists ?? []).filter { $0.navigableID != nil }
        if let navigate, artists.count == 1, let artist = artists.first {
            Button {
                navigate(.artist(artist))
            } label: {
                HStack(spacing: 4) {
                    Text(playerStore.currentTrack?.artistNames ?? artist.name)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("查看艺人详情")
        } else if let navigate, artists.count > 1 {
            Menu {
                ForEach(artists, id: \.stableID) { artist in
                    Button {
                        navigate(.artist(artist))
                    } label: {
                        Label(artist.name, systemImage: "person.wave.2")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(playerStore.currentTrack?.artistNames ?? "")
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("选择艺人查看详情")
        } else {
            Text(playerStore.currentTrack?.artistNames ?? "打开 Spotify 或选择歌单开始播放")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var albumMetadataLink: some View {
        if let album = playerStore.currentTrack?.album,
           album.navigableID != nil,
           !album.name.isEmpty,
           let navigate {
            Button {
                navigate(.album(album))
            } label: {
                HStack(spacing: 4) {
                    Text(album.name)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("查看专辑详情")
        } else if let album = playerStore.currentTrack?.albumTitle, !album.isEmpty {
            Text(album)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private func currentTrackActions(track: SpotifyTrack, compact: Bool) -> some View {
        HStack(spacing: compact ? 10 : 12) {
            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await session.toggleCurrentTrackFavorite() }
            } label: {
                Image(systemName: (playerStore.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                    .font(compact ? .title3 : .title2)
                    .foregroundStyle((playerStore.isCurrentTrackSaved ?? false) ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help((playerStore.isCurrentTrackSaved ?? false) ? "取消收藏" : "收藏到音乐库")

            Menu {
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

                TrackCatalogMenuItems(track: track)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(compact ? .title3 : .title2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("更多曲目操作")
        }
    }

    private var transportControls: some View {
        HStack(spacing: 28) {
            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .font(.title3)
                    .foregroundStyle(playerStore.shuffleEnabled ? .green : .secondary)
            }
            .buttonStyle(.plain)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.skipToPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.togglePlayPause() }
            } label: {
                Image(systemName: playerStore.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.skipToNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                Task { await playerStore.cycleRepeatMode() }
            } label: {
                Image(systemName: repeatIcon)
                    .font(.title3)
                    .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : Color.green)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var volumeControl: some View {
        if playerStore.canAdjustVolume {
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Slider(
                    value: Binding(
                        get: { Double(playerStore.volumePercent) },
                        set: { playerStore.setVolumeDebounced(Int($0.rounded())) }
                    ),
                    in: 0 ... 100
                )
                .tint(.green)

                Image(systemName: "speaker.wave.3.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var footerActions: some View {
        HStack(spacing: 10) {
            Button {
                showDevices = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "hifispeaker.fill")
                    Text(playerStore.activeDevice?.name ?? "选择设备")
                        .lineLimit(1)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .tint(playerStore.activeDevice != nil ? .green : .secondary)

            Spacer()

            Button {
                ClipboardHelper.triggerSelectionHaptic()
                withAnimation(.easeInOut(duration: 0.22)) {
                    showLyrics.toggle()
                }
            } label: {
                Label("歌词", systemImage: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .tint(showLyrics ? .green : .secondary)
            .disabled(playerStore.currentTrack == nil)

            Button {
                showQueue = true
            } label: {
                Label("队列", systemImage: "list.bullet")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
        }
    }

    private var repeatIcon: String {
        switch playerStore.repeatMode {
        case .off, .context: return "repeat"
        case .track: return "repeat.1"
        }
    }
}
