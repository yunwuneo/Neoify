import NeoifyCore
import SwiftUI

struct DevicePickerView: View {
    let playerStore: PlayerStore
    var cloudSyncStore: CloudSyncStore? = nil
    var accentColor: Color = .green

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Spotify Connect 设备", systemImage: "hifispeaker.2.fill")
                    .font(.headline)
                Spacer()
                Button {
                    HapticFeedbackManager.selection()
                    Task { await playerStore.refreshDevices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help("刷新在线设备")
            }

            if playerStore.devices.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "speaker.slash")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("未发现活跃的 Spotify Connect 设备")
                        .font(.subheadline.weight(.semibold))
                    Text("请先在手机、电脑或音响上打开原版 Spotify App，使其进入在线状态后点击重新检测。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        HapticFeedbackManager.selection()
                        Task { await playerStore.refreshPlaybackState() }
                    } label: {
                        Label("重新检测设备", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(NeoifyPressScaleButtonStyle())
                    .neoifyGlassPill(tint: accentColor.opacity(0.24), interactive: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                VStack(spacing: 8) {
                    ForEach(playerStore.devices, id: \.stableID) { device in
                        Button {
                            HapticFeedbackManager.deviceTransfer()
                            Task { await playerStore.transferPlayback(to: device, play: true) }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(device.isActive ? accentColor.opacity(0.18) : Color.secondary.opacity(0.12))
                                        .frame(width: 38, height: 38)
                                    Image(systemName: iconName(for: device.type))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(device.isActive ? accentColor : .secondary)
                                }

                                VStack(alignment: .leading, spacing: 2.5) {
                                    Text(cloudSyncStore?.displayName(for: device) ?? device.name)
                                        .font(.subheadline.weight(device.isActive ? .semibold : .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 5) {
                                        Text(localizedType(device.type))
                                        if device.isActive {
                                            Text("·")
                                            Text(playerStore.isPlaying ? "正在播放" : "当前活跃")
                                                .foregroundStyle(accentColor)
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if let volume = device.volumePercent {
                                    Text("\(volume)%")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .contentTransition(.numericText())
                                }

                                if device.isActive {
                                    if playerStore.isPlaying {
                                        PlayingEqualizerView(isPlaying: true, tint: accentColor, barWidth: 2, maxHeight: 12)
                                    } else {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(accentColor)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .neoifyGlassCard(
                                cornerRadius: 16,
                                tint: device.isActive ? accentColor.opacity(0.16) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(NeoifyPressScaleButtonStyle(pressedScale: 0.97))
                    }
                }
            }
        }
        .padding(16)
        .task {
            await playerStore.refreshDevices()
        }
    }

    private func iconName(for type: String) -> String {
        switch type.lowercased() {
        case "computer": return "laptopcomputer"
        case "smartphone": return "iphone"
        case "tablet": return "ipad"
        case "speaker": return "hifispeaker.fill"
        case "tv": return "tv"
        case "avr", "stb": return "appletv.fill"
        case "automobile": return "car.fill"
        default: return "airplayaudio"
        }
    }

    private func localizedType(_ type: String) -> String {
        switch type.lowercased() {
        case "computer": return "电脑"
        case "smartphone": return "手机"
        case "tablet": return "平板"
        case "speaker": return "音响"
        case "tv": return "电视"
        case "automobile": return "车载"
        default: return type
        }
    }
}
