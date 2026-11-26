import NeoifyCore
import SwiftUI

struct DevicePickerView: View {
    let playerStore: PlayerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Spotify Connect 设备", systemImage: "hifispeaker.2.fill")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await playerStore.refreshDevices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("刷新在线设备")
            }

            if playerStore.devices.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "speaker.slash")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("未发现活跃的 Spotify Connect 设备")
                        .font(.subheadline.weight(.medium))
                    Text("请先在手机、电脑或音响上打开原版 Spotify App，使其进入在线状态后点击重新检测。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重新检测设备") {
                        Task { await playerStore.refreshPlaybackState() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 6) {
                    ForEach(playerStore.devices, id: \.stableID) { device in
                        Button {
                            ClipboardHelper.triggerSelectionHaptic()
                            Task { await playerStore.transferPlayback(to: device, play: true) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: iconName(for: device.type))
                                    .font(.title3)
                                    .foregroundStyle(device.isActive ? .green : .secondary)
                                    .frame(width: 26)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .font(.subheadline.weight(device.isActive ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                    Text(device.type)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if let volume = device.volumePercent {
                                    Text("\(volume)%")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                if device.isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                device.isActive ? Color.green.opacity(0.14) : Color.secondary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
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
}
