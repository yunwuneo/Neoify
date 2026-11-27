import NeoifyCore
import SwiftUI

/// Unified editorial track row used across Playlists, Liked Songs, Albums, Artist Top Tracks, and Search.
/// Features active PlayingEqualizerView, Explicit badge, animated favorite toggle, tabular duration,
/// macOS hover feedback, and a clean overflow menu.
struct TrackRowView<MenuContent: View>: View {
    enum LeadingStyle {
        case index(Int)
        case artwork
        case indexAndArtwork(Int)
    }

    let track: SpotifyTrack
    let leadingStyle: LeadingStyle
    var subtitle: String? = nil
    let isCurrent: Bool
    let isPlaying: Bool
    let isSaved: Bool
    var accentColor: Color = .green
    let onTap: () -> Void
    let onToggleFavorite: () -> Void
    @ViewBuilder let menuContent: () -> MenuContent

    @State private var favoriteBounce = 0

    private var resolvedSubtitle: String {
        if let subtitle, !subtitle.isEmpty {
            return subtitle
        }
        return track.artistNames
    }

    var body: some View {
        HStack(spacing: 12) {
            leadingView

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if isCurrent, case .artwork = leadingStyle {
                        PlayingEqualizerView(isPlaying: isPlaying, tint: accentColor, barWidth: 2, maxHeight: 11)
                    }

                    Text(track.name)
                        .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? accentColor : .primary)
                        .lineLimit(1)

                    if track.explicit == true {
                        Text("E")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                }

                if !resolvedSubtitle.isEmpty {
                    Text(resolvedSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                favoriteBounce += 1
                HapticFeedbackManager.favorite(willSave: !isSaved)
                onToggleFavorite()
            } label: {
                Image(systemName: isSaved ? "heart.fill" : "heart")
                    .font(.subheadline)
                    .foregroundStyle(isSaved ? accentColor : .secondary.opacity(0.7))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: favoriteBounce)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(NeoifyPressScaleButtonStyle())

            Text(PlaybackTimeFormatter.format(milliseconds: track.effectiveDurationMs))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)

            Menu {
                menuContent()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCurrent ? accentColor.opacity(0.09) : Color.clear)
        )
        .neoifyHoverRow(cornerRadius: 12)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticFeedbackManager.selection()
            onTap()
        }
        .contextMenu {
            menuContent()
        }
    }

    @ViewBuilder
    private var leadingView: some View {
        switch leadingStyle {
        case .index(let number):
            indexBadge(number: number)
                .frame(width: 26, alignment: .trailing)

        case .artwork:
            ArtworkView(url: track.artworkURL, cornerRadius: 8)
                .frame(width: 46, height: 46)

        case .indexAndArtwork(let number):
            HStack(spacing: 10) {
                indexBadge(number: number)
                    .frame(width: 22, alignment: .trailing)
                ArtworkView(url: track.artworkURL, cornerRadius: 7)
                    .frame(width: 42, height: 42)
            }
        }
    }

    @ViewBuilder
    private func indexBadge(number: Int) -> some View {
        if isCurrent {
            PlayingEqualizerView(isPlaying: isPlaying, tint: accentColor, barWidth: 2.2, maxHeight: 12)
        } else {
            Text("\(number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
