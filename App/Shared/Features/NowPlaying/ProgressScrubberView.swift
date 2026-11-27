import NeoifyCore
import SwiftUI

struct ProgressScrubberView: View {
    let playerStore: PlayerStore
    var compact: Bool = false
    var accentColor: Color = .green

    @AppStorage(NeoifyPreferencesKey.showRemainingTime) private var showRemainingTime = true
    @State private var isDragging = false
    @State private var draggedMs: Double = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: playerStore.isPlaying ? 0.5 : 5.0)) { _ in
            let duration = max(1, playerStore.durationMs)
            let displayedMs = isDragging ? draggedMs : Double(playerStore.interpolatedProgressMs())
            let clampedMs = min(displayedMs, Double(duration))

            VStack(spacing: compact ? 1 : 4) {
                FluidSliderView(
                    value: clampedMs,
                    range: 0 ... Double(duration),
                    accentColor: accentColor,
                    restingHeight: compact ? 4 : 5.5,
                    activeHeight: compact ? 7.5 : 10,
                    hitTargetHeight: compact ? 18 : 26,
                    isDisabled: playerStore.currentTrack == nil || playerStore.isShowingCachedPlayback,
                    onEditingChanged: { editing in
                        if editing {
                            isDragging = true
                            draggedMs = Double(playerStore.interpolatedProgressMs())
                            playerStore.beginScrubbing(progressMs: Int(draggedMs))
                            HapticFeedbackManager.scrubStart()
                        } else {
                            isDragging = false
                            playerStore.commitSeek(progressMs: Int(draggedMs))
                            HapticFeedbackManager.scrubCommit()
                        }
                    },
                    onValueChanged: { newValue in
                        draggedMs = newValue
                        if isDragging {
                            playerStore.updateScrubbing(progressMs: Int(newValue))
                        }
                    }
                )

                HStack {
                    Text(PlaybackTimeFormatter.format(milliseconds: Int(clampedMs)))
                        .foregroundStyle(isDragging ? .primary : .secondary)
                        .contentTransition(.numericText())
                        .scaleEffect(isDragging ? 1.06 : 1.0, anchor: .leading)

                    Spacer()

                    Button {
                        HapticFeedbackManager.selection()
                        showRemainingTime.toggle()
                    } label: {
                        Text(rightTimestampText(elapsedMs: Int(clampedMs)))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.plain)
                    .help(showRemainingTime ? "切换为总时长" : "切换为剩余时长")
                }
                .font((compact ? Font.caption2 : Font.caption).monospacedDigit().weight(isDragging ? .semibold : .medium))
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isDragging)
            }
        }
    }

    private func rightTimestampText(elapsedMs: Int) -> String {
        guard playerStore.currentTrack != nil else {
            return PlaybackTimeFormatter.format(milliseconds: 0)
        }
        if showRemainingTime {
            return PlaybackTimeFormatter.formatRemaining(elapsedMs: elapsedMs, durationMs: playerStore.durationMs)
        }
        return PlaybackTimeFormatter.format(milliseconds: playerStore.durationMs)
    }
}

/// Apple Music-inspired fluid capsule volume control with expressive low/high speaker feedback.
struct FluidVolumeControl: View {
    let playerStore: PlayerStore
    var accentColor: Color = .green
    var compact: Bool = false

    @State private var isDragging = false

    var body: some View {
        if playerStore.canAdjustVolume {
            HStack(spacing: compact ? 8 : 12) {
                Button {
                    HapticFeedbackManager.selection()
                    playerStore.toggleMute()
                } label: {
                    Image(systemName: playerStore.isMuted ? "speaker.slash.fill" : "speaker.fill")
                        .font(compact ? .caption2 : .caption)
                        .foregroundStyle(playerStore.isMuted ? accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .scaleEffect(isDragging && playerStore.volumePercent <= 5 ? 1.2 : 1.0)
                        .frame(width: compact ? 16 : 20, height: compact ? 16 : 20)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help(playerStore.isMuted ? "恢复音量 (⌥⌘↓)" : "静音 (⌥⌘↓)")

                FluidSliderView(
                    value: Double(playerStore.volumePercent),
                    range: 0 ... 100,
                    accentColor: accentColor,
                    restingHeight: compact ? 4 : 5,
                    activeHeight: compact ? 7 : 9,
                    hitTargetHeight: compact ? 18 : 24,
                    onEditingChanged: { editing in
                        isDragging = editing
                        if editing {
                            HapticFeedbackManager.scrubStart()
                        }
                    },
                    onValueChanged: { newValue in
                        playerStore.setVolumeDebounced(Int(newValue.rounded()))
                    }
                )

                Button {
                    HapticFeedbackManager.selection()
                    playerStore.adjustVolume(by: 15)
                } label: {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(compact ? .caption2 : .caption)
                        .foregroundStyle(isDragging && playerStore.volumePercent >= 95 ? accentColor : .secondary)
                        .scaleEffect(isDragging && playerStore.volumePercent >= 95 ? 1.2 : 1.0)
                        .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)
                }
                .buttonStyle(NeoifyPressScaleButtonStyle())
                .help("增大音量 (⌘↑)")
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.72), value: isDragging)
        }
    }
}
