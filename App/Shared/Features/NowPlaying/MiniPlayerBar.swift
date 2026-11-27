import NeoifyCore
import SwiftUI

struct MiniPlayerBar: View {
    let session: AppSessionStore
    var onExpand: (() -> Void)? = nil

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var accessoryPlacement
    #endif
    @Environment(\.neoifyNavigate) private var navigate

    @State private var showDevices = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var favoriteBounce = 0

    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: playerStore.currentTrack?.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    var body: some View {
        #if os(macOS)
        macOSFloatingDock
        #else
        iOSFloatingBar
        #endif
    }

    #if os(iOS)
    private var iOSFloatingBar: some View {
        let isInline = accessoryPlacement == .inline
        let isSaved = playerStore.isCurrentTrackSaved ?? false

        return HStack(spacing: isInline ? 8 : 11) {
            ArtworkView(
                url: playerStore.currentTrack?.artworkURL,
                cornerRadius: isInline ? 6 : 8,
                preservePreviousDuringTransition: true
            )
            .frame(width: isInline ? 28 : 38, height: isInline ? 28 : 38)
            .shadow(color: accentColor.opacity(0.28), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    if playerStore.isPlaying && !isInline {
                        PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 1.8, maxHeight: 9)
                    }
                    Text(playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"))
                        .font(isInline ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                        .lineLimit(1)
                }

                if !isInline {
                    Text(playerStore.currentTrack?.artistNames ?? (playerStore.activeDevice?.name ?? "点按前往播放页"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                HapticFeedbackManager.selection()
                onExpand?()
            }

            if !isInline, playerStore.currentTrack != nil {
                Button {
                    favoriteBounce += 1
                    HapticFeedbackManager.favorite(willSave: !isSaved)
                    Task { await session.toggleCurrentTrackFavorite() }
                } label: {
                    Image(systemName: isSaved ? "heart.fill" : "heart")
                        .font(.subheadline)
                        .foregroundStyle(isSaved ? accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: favoriteBounce)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
            }

            Button {
                HapticFeedbackManager.playPause(willPlay: !playerStore.isPlaying)
                Task { await playerStore.togglePlayPause() }
            } label: {
                Image(systemName: playerStore.isPlaying ? "pause.fill" : "play.fill")
                    .font(isInline ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())

            Button {
                HapticFeedbackManager.trackSkip()
                Task { await playerStore.skipToNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(isInline ? .caption : .subheadline)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
        }
        .padding(.horizontal, isInline ? 10 : 14)
        .padding(.vertical, isInline ? 4 : 6)
    }
    #endif

    #if os(macOS)
    /// Sleek macOS 26 floating Liquid Glass dock shown when browsing Library, Search, Catalog, or Settings.
    private var macOSFloatingDock: some View {
        let isSaved = playerStore.isCurrentTrackSaved ?? false

        return HStack(spacing: 18) {
            // Left: Track info & return-to-stage trigger
            HStack(spacing: 12) {
                ArtworkView(
                    url: playerStore.currentTrack?.artworkURL,
                    cornerRadius: 10,
                    preservePreviousDuringTransition: true
                )
                .frame(width: 46, height: 46)
                .shadow(color: accentColor.opacity(0.28), radius: 8, y: 3)
                .neoifyHoverScale(1.05)

                VStack(alignment: .leading, spacing: 2) {
                    Text(playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(playerStore.currentTrack?.artistNames ?? (playerStore.activeDevice?.name ?? "前往现正播放"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .contentShape(Rectangle())
            .onTapGesture { onExpand?() }
            .help("前往现正播放 (⌘1)")
            .frame(minWidth: 180, maxWidth: 240, alignment: .leading)

            if playerStore.currentTrack != nil {
                Button {
                    favoriteBounce += 1
                    Task { await session.toggleCurrentTrackFavorite() }
                } label: {
                    Image(systemName: isSaved ? "heart.fill" : "heart")
                        .font(.subheadline)
                        .foregroundStyle(isSaved ? accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: favoriteBounce)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.12)
                .help("收藏 / 取消收藏 (⌘L)")
            }

            // Center: Sculpted transport + fluid scrubber
            VStack(spacing: 4) {
                HStack(spacing: 20) {
                    Button {
                        Task { await playerStore.toggleShuffle() }
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "shuffle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(playerStore.shuffleEnabled ? accentColor : .secondary)
                            ActiveControlDot(isActive: playerStore.shuffleEnabled, color: accentColor)
                        }
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.1)
                    .help("随机播放 (⇧⌘S)")

                    Button {
                        Task { await playerStore.skipToPrevious() }
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.subheadline)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.1)
                    .help("上一首 (⌘←)")

                    Button {
                        Task { await playerStore.togglePlayPause() }
                    } label: {
                        Image(systemName: playerStore.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.primary)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 34, height: 34)
                            .background(accentColor.opacity(0.24), in: Circle())
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.07)
                    .help(playerStore.isPlaying ? "暂停 (Space / ⌘P)" : "播放 (Space / ⌘P)")

                    Button {
                        Task { await playerStore.skipToNext() }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.subheadline)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.1)
                    .help("下一首 (⌘→)")

                    Button {
                        Task { await playerStore.cycleRepeatMode() }
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: playerStore.repeatMode == .track ? "repeat.1" : "repeat")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : accentColor)
                                .contentTransition(.symbolEffect(.replace))
                            ActiveControlDot(isActive: playerStore.repeatMode != .off, color: accentColor)
                        }
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.1)
                    .help("循环模式 (⇧⌘R)")
                }

                ProgressScrubberView(playerStore: playerStore, compact: true, accentColor: accentColor)
            }
            .frame(maxWidth: 440)

            Spacer(minLength: 4)

            // Right: Lyrics, Queue, Devices, Volume
            HStack(spacing: 12) {
                Button {
                    showLyrics.toggle()
                } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.subheadline)
                        .foregroundStyle(showLyrics ? accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)
                .help("同步歌词 (⇧⌘L)")
                .disabled(playerStore.currentTrack == nil)
                .popover(isPresented: $showLyrics) {
                    LyricsView(session: session, compact: true, accentColor: accentColor)
                        .frame(width: 360, height: 440)
                }

                Button {
                    showQueue.toggle()
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.subheadline)
                        .foregroundStyle(showQueue ? accentColor : .secondary)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)
                .help("播放队列 (⇧⌘Q)")
                .popover(isPresented: $showQueue) {
                    QueueSheetView(session: session) { destination in
                        showQueue = false
                        navigate?(destination)
                    }
                    .frame(width: 360, height: 440)
                }

                Button {
                    showDevices.toggle()
                } label: {
                    Image(systemName: "hifispeaker.fill")
                        .font(.subheadline)
                        .foregroundStyle(playerStore.activeDevice != nil ? accentColor : .secondary)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)
                .help(playerStore.activeDevice?.name ?? "切换播放设备 (⇧⌘D)")
                .popover(isPresented: $showDevices) {
                    DevicePickerView(playerStore: playerStore, cloudSyncStore: session.cloudSyncStore, accentColor: accentColor)
                        .frame(width: 320)
                }

                if playerStore.canAdjustVolume {
                    FluidVolumeControl(playerStore: playerStore, accentColor: accentColor, compact: true)
                        .frame(width: 112)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .neoifyGlassCard(cornerRadius: 22, tint: accentColor.opacity(0.08))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.14), radius: 20, y: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .padding(.top, 4)
        .animation(.easeInOut(duration: 0.65), value: palette)
    }
    #endif
}
