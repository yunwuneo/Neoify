import SwiftUI

/// Apple Music / iOS 26 style frameless capsule slider that expands gracefully on drag or press.
/// Supports both tap-to-jump and continuous horizontal scrubbing across iOS and macOS.
struct FluidSliderView: View {
    let value: Double
    let range: ClosedRange<Double>
    var accentColor: Color = .green
    var restingHeight: CGFloat = 5
    var activeHeight: CGFloat = 10
    var hitTargetHeight: CGFloat = 28
    var isDisabled: Bool = false
    var onEditingChanged: ((Bool) -> Void)? = nil
    var onValueChanged: (Double) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragging = false
    @State private var isHovered = false

    private var normalizedProgress: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let ratio = (value - range.lowerBound) / span
        return CGFloat(min(1, max(0, ratio)))
    }

    private var currentTrackHeight: CGFloat {
        if isDragging {
            return activeHeight
        }
        #if os(macOS)
        if isHovered && !isDisabled {
            return restingHeight + 2.0
        }
        #endif
        return restingHeight
    }

    private var fillColor: Color {
        if isDragging {
            return accentColor
        }
        return colorScheme == .dark ? .white.opacity(0.86) : .primary.opacity(0.78)
    }

    private var trackBackgroundColor: Color {
        colorScheme == .dark ? .white.opacity(0.16) : .primary.opacity(0.12)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let filledWidth = max(currentTrackHeight, width * normalizedProgress)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(trackBackgroundColor)
                    .frame(height: currentTrackHeight)

                Capsule(style: .continuous)
                    .fill(fillColor)
                    .frame(
                        width: normalizedProgress <= 0.001 ? 0 : min(width, filledWidth),
                        height: currentTrackHeight
                    )
                    .shadow(
                        color: isDragging ? accentColor.opacity(0.50) : .clear,
                        radius: isDragging ? 8 : 0,
                        y: 0
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard !isDisabled else { return }
                        if !isDragging {
                            isDragging = true
                            onEditingChanged?(true)
                        }
                        let ratio = min(1, max(0, Double(gesture.location.x / width)))
                        let newValue = range.lowerBound + (range.upperBound - range.lowerBound) * ratio
                        onValueChanged(newValue)
                    }
                    .onEnded { gesture in
                        guard !isDisabled else { return }
                        let ratio = min(1, max(0, Double(gesture.location.x / width)))
                        let finalValue = range.lowerBound + (range.upperBound - range.lowerBound) * ratio
                        onValueChanged(finalValue)
                        isDragging = false
                        onEditingChanged?(false)
                    }
            )
            #if os(macOS)
            .onHover { hovering in
                isHovered = hovering
            }
            #endif
        }
        .frame(height: hitTargetHeight)
        .opacity(isDisabled ? 0.62 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.78), value: isDragging)
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}
