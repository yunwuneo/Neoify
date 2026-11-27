#if os(macOS)
import AppKit
import NeoifyCore
import SwiftUI

struct MenuBarPlayerView: View {
    let session: AppSessionStore
    let authPresenter: WebAuthSessionPresenter
    var onPopoverVisibilityChange: (Bool) -> Void

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @State private var showDevices = false
    @State private var favoriteBounce = 0

    private var playerStore: PlayerStore { session.playerStore }

    private var palette: ArtworkPalette {
        session.artworkPaletteStore.palette(for: playerStore.currentTrack?.artworkURL)
    }

    private var accentColor: Color {
        palette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
    }

    var body: some View {
        ZStack {
            AmbientArtworkBackground(
                palette: palette,
                isPlaying: playerStore.isPlaying,
                intensity: .compact
            )

            VStack(spacing: 14) {
                switch session.phase {
                case .authenticated:
                    authenticatedContent
                case .loading:
                    ProgressView("正在加载…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                case .needsClientID, .unauthenticated:
                    unauthenticatedContent
                }
            }
            .padding(16)
        }
        .frame(width: 332)
        .trackArtworkPalette(
            url: playerStore.currentTrack?.artworkURL,
            store: session.artworkPaletteStore
        )
        .onAppear {
            onPopoverVisibilityChange(true)
        }
        .onDisappear {
            onPopoverVisibilityChange(false)
        }
    }

    private var authenticatedContent: some View {
        let isSaved = playerStore.isCurrentTrackSaved ?? false

        return VStack(spacing: 14) {
            if playerStore.isRateLimited {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .foregroundStyle(.orange)
                    Text("API 冷却中（\(playerStore.rateLimitRemainingSeconds)s）")
                        .font(.caption)
                        .contentTransition(.numericText())
                    Spacer()
                }
                .padding(8)
                .neoifyGlassCard(cornerRadius: 10, tint: .orange.opacity(0.18))
            }

            // Track header
            HStack(spacing: 12) {
                ArtworkView(
                    url: playerStore.currentTrack?.artworkURL,
                    cornerRadius: 12,
                    preservePreviousDuringTransition: true
                )
                .frame(width: 60, height: 60)
                .shadow(color: accentColor.opacity(0.32), radius: 10, y: 4)
                .onTapGesture { openMainWindow() }

                VStack(alignment: .leading, spacing: 3) {
                    MarqueeText(
                        text: playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"),
                        font: .subheadline.weight(.bold)
                    )
                    Text(playerStore.currentTrack?.artistNames ?? "请在 Spotify 启动设备")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let device = playerStore.activeDevice {
                        HStack(spacing: 5) {
                            if playerStore.isPlaying {
                                PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 1.8, maxHeight: 8)
                            } else {
                                Image(systemName: "hifispeaker.fill")
                                    .font(.caption2)
                                    .foregroundStyle(accentColor)
                            }
                            Text(device.name)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(accentColor)
                                .lineLimit(1)
                        }
                    } else if playerStore.isNoActiveDevice || playerStore.isShowingCachedPlayback {
                        HStack(spacing: 4) {
                            Image(systemName: playerStore.devices.isEmpty ? "hifispeaker.slash" : "hifispeaker.2")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(playerStore.devices.isEmpty ? "未连接设备" : "未连接 · \(playerStore.devices.count) 台可用")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                if playerStore.currentTrack != nil {
                    Button {
                        favoriteBounce += 1
                        Task { await session.toggleCurrentTrackFavorite() }
                    } label: {
                        Image(systemName: isSaved ? "heart.fill" : "heart")
                            .font(.body)
                            .foregroundStyle(isSaved ? accentColor : .secondary)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: favoriteBounce)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyHoverScale(1.1)
                }
            }

            ProgressScrubberView(playerStore: playerStore, compact: true, accentColor: accentColor)

            // Clean sculpted transport controls
            HStack(spacing: 0) {
                Button {
                    Task { await playerStore.toggleShuffle() }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "shuffle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(playerStore.shuffleEnabled ? accentColor : .secondary)
                            .frame(width: 28, height: 24)
                        ActiveControlDot(isActive: playerStore.shuffleEnabled, color: accentColor)
                    }
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)

                Spacer()

                Button {
                    Task { await playerStore.skipToPrevious() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.body)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)

                Spacer()

                Button {
                    Task { await playerStore.togglePlayPause() }
                } label: {
                    Image(systemName: playerStore.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .offset(x: playerStore.isPlaying ? 0 : 1)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.90))
                .neoifyGlassCircle(tint: accentColor.opacity(0.28), interactive: true)
                .neoifyHoverScale(1.06)

                Spacer()

                Button {
                    Task { await playerStore.skipToNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)

                Spacer()

                Button {
                    Task { await playerStore.cycleRepeatMode() }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: playerStore.repeatMode == .track ? "repeat.1" : "repeat")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : accentColor)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 28, height: 24)
                        ActiveControlDot(isActive: playerStore.repeatMode != .off, color: accentColor)
                    }
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .neoifyHoverScale(1.1)
            }
            .padding(.horizontal, 6)

            if playerStore.canAdjustVolume {
                FluidVolumeControl(playerStore: playerStore, accentColor: accentColor, compact: true)
            }

            // Device inline toggle + Open Main Window
            GlassEffectContainer(spacing: 10) {
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            showDevices.toggle()
                        }
                        if showDevices {
                            Task { await playerStore.refreshDevices() }
                        }
                    } label: {
                        Label(showDevices ? "收起设备" : "切换设备", systemImage: "hifispeaker.2")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassPill(tint: showDevices ? accentColor.opacity(0.18) : nil, interactive: true)
                    .neoifyHoverScale(1.03)

                    Spacer()

                    Button {
                        openMainWindow()
                    } label: {
                        Label("打开主窗口", systemImage: "macwindow")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassPill(interactive: true)
                    .neoifyHoverScale(1.03)
                }
            }

            if showDevices {
                DevicePickerView(playerStore: playerStore, cloudSyncStore: session.cloudSyncStore, accentColor: accentColor)
                    .padding(-12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var unauthenticatedContent: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("尚未连接 Spotify")
                .font(.headline)
            Text("请打开主窗口完成 Client ID 配置与 OAuth 登录。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                openMainWindow()
            } label: {
                Text("打开 Neoify 主窗口")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())
            .neoifyGlassPill(tint: .green.opacity(0.28), interactive: true)
        }
        .padding(.vertical, 12)
    }

    private func openMainWindow() {
        openWindow(id: NeoifyApp.mainWindowID)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
#endif
