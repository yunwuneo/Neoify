import SwiftUI

/// Smooth Apple Music-style auto-scrolling marquee label for overflowing track titles.
/// Renders static text with zero animation overhead whenever the string fits or Reduce Motion is enabled.
struct MarqueeText: View {
    let text: String
    var font: Font = .title3.weight(.bold)
    var alignment: Alignment = .leading
    var speed: CGFloat = 32
    var pauseDuration: Duration = .seconds(2.6)
    var spacing: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var isAnimating = false

    private var shouldScroll: Bool {
        !reduceMotion && textWidth > containerWidth + 2 && containerWidth > 10
    }

    var body: some View {
        GeometryReader { geometry in
            let currentWidth = geometry.size.width

            ZStack(alignment: alignment) {
                if shouldScroll {
                    HStack(spacing: spacing) {
                        labelView
                        labelView
                    }
                    .offset(x: offsetX)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    labelView
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: currentWidth, alignment: alignment)
                }
            }
            .frame(width: currentWidth, alignment: alignment)
            .clipped()
            .mask(fadeMask)
            .onAppear {
                containerWidth = currentWidth
            }
            .onChange(of: currentWidth) { _, newWidth in
                containerWidth = newWidth
            }
        }
        .frame(height: measuredHeight)
        .background(
            labelView
                .fixedSize(horizontal: true, vertical: false)
                .hidden()
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear {
                                textWidth = proxy.size.width
                                measuredHeight = max(18, proxy.size.height)
                            }
                            .onChange(of: proxy.size) { _, newSize in
                                textWidth = newSize.width
                                measuredHeight = max(18, newSize.height)
                            }
                    }
                )
        )
        .task(id: "\(text)|\(Int(textWidth))|\(Int(containerWidth))|\(reduceMotion)") {
            offsetX = 0
            isAnimating = false
            guard shouldScroll else { return }

            let travelDistance = textWidth + spacing
            let scrollDuration = max(2.0, Double(travelDistance / max(12, speed)))

            while !Task.isCancelled {
                offsetX = 0
                isAnimating = false
                try? await Task.sleep(for: pauseDuration)
                guard !Task.isCancelled else { break }

                isAnimating = true
                withAnimation(.linear(duration: scrollDuration)) {
                    offsetX = -travelDistance
                }
                try? await Task.sleep(for: .seconds(scrollDuration))
                guard !Task.isCancelled else { break }

                // Snap back invisibly to loop start
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    offsetX = 0
                    isAnimating = false
                }
            }
        }
    }

    @State private var measuredHeight: CGFloat = 26

    private var labelView: some View {
        Text(text)
            .font(font)
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var fadeMask: some View {
        if shouldScroll {
            LinearGradient(
                stops: [
                    .init(color: isAnimating ? .clear : .black, location: 0.0),
                    .init(color: .black, location: 0.05),
                    .init(color: .black, location: 0.92),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        } else {
            Rectangle().fill(.black)
        }
    }
}
