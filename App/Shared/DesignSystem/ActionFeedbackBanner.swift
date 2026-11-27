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

            Text(feedback.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.16), radius: 12, y: 6)
        .contentShape(Capsule())
        .onTapGesture {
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
            .animation(.spring(duration: 0.28), value: session.actionFeedback?.id)
    }
}

extension View {
    func actionFeedbackOverlay(session: AppSessionStore) -> some View {
        modifier(ActionFeedbackOverlayModifier(session: session))
    }
}
