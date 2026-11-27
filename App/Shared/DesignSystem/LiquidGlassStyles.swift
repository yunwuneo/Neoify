import SwiftUI

extension View {
    /// Liquid Glass surface card with optional subtle tint and interactive optical response.
    @ViewBuilder
    func neoifyGlassCard(
        cornerRadius: CGFloat = 18,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let baseGlass: Glass = {
            var glass: Glass = .regular
            if let tint {
                glass = glass.tint(tint)
            }
            if interactive {
                glass = glass.interactive()
            }
            return glass
        }()

        self
            .glassEffect(baseGlass, in: .rect(cornerRadius: cornerRadius))
    }

    /// Liquid Glass capsule pill suited for secondary transport actions, chips, and banners.
    @ViewBuilder
    func neoifyGlassPill(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        let baseGlass: Glass = {
            var glass: Glass = .regular
            if let tint {
                glass = glass.tint(tint)
            }
            if interactive {
                glass = glass.interactive()
            }
            return glass
        }()

        self
            .glassEffect(baseGlass, in: .capsule)
    }

    /// Liquid Glass circular surface suited for transport controls and floating icon buttons.
    @ViewBuilder
    func neoifyGlassCircle(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        let baseGlass: Glass = {
            var glass: Glass = .regular
            if let tint {
                glass = glass.tint(tint)
            }
            if interactive {
                glass = glass.interactive()
            }
            return glass
        }()

        self
            .glassEffect(baseGlass, in: .circle)
    }

    /// Subtle pointer hover elevation on macOS (no-op on iOS).
    func neoifyHoverScale(_ scale: CGFloat = 1.06) -> some View {
        modifier(NeoifyHoverScaleModifier(scale: scale))
    }

    /// Subtle translucent hover highlight suited for track rows and list items on macOS.
    func neoifyHoverRow(cornerRadius: CGFloat = 10) -> some View {
        modifier(NeoifyHoverRowModifier(cornerRadius: cornerRadius))
    }
}

/// Elastic tactile press-down button style inspired by Apple Music & native iOS/macOS controls.
struct NeoifyPressScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.91
    var pressedOpacity: Double = 0.85

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? pressedOpacity : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

/// Minimalist glowing dot rendered beneath active toggle controls (Shuffle / Repeat).
struct ActiveControlDot: View {
    let isActive: Bool
    var color: Color = .green

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 4, height: 4)
            .opacity(isActive ? 1 : 0)
            .scaleEffect(isActive ? 1 : 0.3)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isActive)
    }
}

private struct NeoifyHoverScaleModifier: ViewModifier {
    let scale: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .scaleEffect(isHovered ? scale : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
        #else
        content
        #endif
    }
}

private struct NeoifyHoverRowModifier: ViewModifier {
    let cornerRadius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.055) : Color.clear)
            )
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
        #else
        content
        #endif
    }
}

/// Compact 3-bar audio level indicator shown on the currently playing track row or active device pill.
/// Respects Accessibility Reduce Motion and settles gracefully when paused.
struct PlayingEqualizerView: View {
    let isPlaying: Bool
    var tint: Color = .green
    var barWidth: CGFloat = 2.5
    var maxHeight: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if isPlaying && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                bars(heights: [
                    normalizedHeight(phase: t * 5.2),
                    normalizedHeight(phase: t * 6.4 + 1.4),
                    normalizedHeight(phase: t * 4.7 + 2.7)
                ])
            }
        } else {
            bars(heights: isPlaying ? [0.68, 1.0, 0.52] : [0.30, 0.42, 0.26])
        }
    }

    private func bars(heights: [CGFloat]) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0 ..< heights.count, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(tint)
                    .frame(width: barWidth, height: max(3, maxHeight * heights[index]))
            }
        }
        .frame(height: maxHeight, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func normalizedHeight(phase: Double) -> CGFloat {
        let wave = (sin(phase) + 1.0) * 0.5
        return CGFloat(0.28 + wave * 0.72)
    }
}
