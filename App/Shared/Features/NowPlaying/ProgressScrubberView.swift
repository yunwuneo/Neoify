import NeoifyCore
import SwiftUI

struct ProgressScrubberView: View {
    let playerStore: PlayerStore
    var compact: Bool = false

    @State private var isDragging = false
    @State private var draggedMs: Double = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: playerStore.isPlaying ? 0.5 : 5.0)) { _ in
            let duration = max(1, playerStore.durationMs)
            let displayedMs = isDragging ? draggedMs : Double(playerStore.interpolatedProgressMs())

            VStack(spacing: compact ? 2 : 6) {
                Slider(
                    value: Binding(
                        get: { min(displayedMs, Double(duration)) },
                        set: { newValue in
                            draggedMs = newValue
                            if isDragging {
                                playerStore.updateScrubbing(progressMs: Int(newValue))
                            }
                        }
                    ),
                    in: 0 ... Double(duration),
                    onEditingChanged: { editing in
                        if editing {
                            isDragging = true
                            draggedMs = Double(playerStore.interpolatedProgressMs())
                            playerStore.beginScrubbing(progressMs: Int(draggedMs))
                        } else {
                            isDragging = false
                            playerStore.commitSeek(progressMs: Int(draggedMs))
                        }
                    }
                )
                .disabled(playerStore.currentTrack == nil)
                .tint(.green)

                HStack {
                    Text(PlaybackTimeFormatter.format(milliseconds: Int(displayedMs)))
                    Spacer()
                    Text(PlaybackTimeFormatter.format(milliseconds: playerStore.durationMs))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }
}
