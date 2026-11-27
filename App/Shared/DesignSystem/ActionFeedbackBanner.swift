import NeoifyCore
import SwiftUI

struct ActionFeedbackBanner: View {
    let feedback: AppSessionStore.ActionFeedback
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: feedback.systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(feedback.isError ? .orange : .green)
                .symbolEffect(.bounce, value: feedback.id)

            Text(feedback.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .neoifyGlassPill(
            tint: feedback.isError ? .orange.opacity(0.18) : .green.opacity(0.14),
            interactive: true
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .contentShape(Capsule())
        .onTapGesture {
            HapticFeedbackManager.selection()
            onDismiss()
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(feedback.message)
    }
}

struct ActionFeedbackOverlayModifier: ViewModifier {
    let session: AppSessionStore

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let feedback = session.actionFeedback {
                    ActionFeedbackBanner(feedback: feedback) {
                        session.dismissFeedback()
                    }
                    .padding(.top, 12)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: session.actionFeedback?.id)
            .onChange(of: session.actionFeedback?.id) { _, _ in
                guard let feedback = session.actionFeedback else { return }
                if feedback.isError {
                    HapticFeedbackManager.error()
                } else {
                    HapticFeedbackManager.success()
                }
            }
    }
}

extension View {
    func actionFeedbackOverlay(session: AppSessionStore) -> some View {
        modifier(ActionFeedbackOverlayModifier(session: session))
    }
}
