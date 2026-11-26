#if os(macOS)
import AppKit
import NeoifyCore
import SwiftUI

struct MenuBarPlayerView: View {
    let session: AppSessionStore
    let authPresenter: WebAuthSessionPresenter
    var onPopoverVisibilityChange: (Bool) -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var showDevices = false

    private var playerStore: PlayerStore { session.playerStore }

    var body: some View {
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
        .frame(width: 320)
        .onAppear {
            onPopoverVisibilityChange(true)
        }
        .onDisappear {
            onPopoverVisibilityChange(false)
        }
    }

    private var authenticatedContent: some View {
        VStack(spacing: 14) {
            if playerStore.isRateLimited {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass")
                        .foregroundStyle(.orange)
                    Text("API 冷却中（\(playerStore.rateLimitRemainingSeconds)s）")
                        .font(.caption)
                    Spacer()
                }
                .padding(8)
                .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Track header
            HStack(spacing: 12) {
                ArtworkView(url: playerStore.currentTrack?.artworkURL, cornerRadius: 10)
                    .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 3) {
                    Text(playerStore.currentTrack?.name ?? (playerStore.isNoActiveDevice ? "无活跃设备" : "未在播放"))
                        .font(.headline)
                        .lineLimit(1)
                    Text(playerStore.currentTrack?.artistNames ?? "请在 Spotify 启动设备")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let device = playerStore.activeDevice {
                        Label(device.name, systemImage: "hifispeaker.fill")
                            .font(.caption2)
                            .foregroundStyle(.green)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if playerStore.currentTrack != nil {
                    Button {
                        Task { await session.toggleCurrentTrackFavorite() }
                    } label: {
                        Image(systemName: (playerStore.isCurrentTrackSaved ?? false) ? "heart.fill" : "heart")
                            .foregroundStyle((playerStore.isCurrentTrackSaved ?? false) ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            ProgressScrubberView(playerStore: playerStore, compact: true)

            // Transport controls
            HStack(spacing: 22) {
                Button {
                    Task { await playerStore.toggleShuffle() }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.caption)
                        .foregroundStyle(playerStore.shuffleEnabled ? .green : .secondary)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playerStore.skipToPrevious() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playerStore.togglePlayPause() }
                } label: {
                    Image(systemName: playerStore.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 36))
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playerStore.skipToNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await playerStore.cycleRepeatMode() }
                } label: {
                    Image(systemName: playerStore.repeatMode == .track ? "repeat.1" : "repeat")
                        .font(.caption)
                        .foregroundStyle(playerStore.repeatMode == .off ? Color.secondary : Color.green)
                }
                .buttonStyle(.plain)
            }

            if playerStore.canAdjustVolume {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill")
                        .font(.caption2)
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
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Device inline toggle + Open Main Window
            HStack {
                Button {
                    showDevices.toggle()
                    if showDevices {
                        Task { await playerStore.refreshDevices() }
                    }
                } label: {
                    Label(showDevices ? "收起设备" : "切换设备", systemImage: "hifispeaker.2")
                        .font(.caption)
                }
                .buttonStyle(.borderless)

                Spacer()

                Button {
                    openMainWindow()
                } label: {
                    Label("打开主窗口", systemImage: "macwindow")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            if showDevices {
                DevicePickerView(playerStore: playerStore)
                    .padding(-12)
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
            Button("打开 Neoify 主窗口") {
                openMainWindow()
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
        }
        .padding(.vertical, 12)
    }

    private func openMainWindow() {
        openWindow(id: NeoifyApp.mainWindowID)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
#endif
