import NeoifyCore
import SwiftUI

/// Full-bleed atmospheric editorial hero header shared by Playlist, Liked Songs, Album, and Artist pages.
/// Adapts naturally between centered vertical iPhone hero and spacious horizontal macOS / iPad editorial layout.
struct EditorialHeroHeader<Artwork: View, Subtitle: View, Actions: View>: View {
    let palette: ArtworkPalette
    let badge: String?
    let title: String
    let description: String?
    let metadataItems: [String]
    var isCircularArtwork: Bool = false
    @ViewBuilder var artwork: () -> Artwork
    @ViewBuilder var subtitle: () -> Subtitle
    @ViewBuilder var actions: () -> Actions

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var useHorizontalLayout: Bool {
        #if os(macOS)
        return true
        #else
        return horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        ZStack(alignment: .top) {
            AmbientArtworkBackground(palette: palette, intensity: .editorialHero)
                .ignoresSafeArea(edges: .top)

            Group {
                if useHorizontalLayout {
                    horizontalContent
                } else {
                    verticalContent
                }
            }
            .padding(.horizontal, useHorizontalLayout ? 28 : 20)
            .padding(.top, useHorizontalLayout ? 24 : 14)
            .padding(.bottom, 22)
        }
    }

    private var verticalContent: some View {
        VStack(spacing: 14) {
            artwork()
                .frame(width: 204, height: 204)
                .shadow(color: .black.opacity(0.24), radius: 22, y: 12)

            VStack(spacing: 6) {
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                }

                Text(title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                subtitle()

                if let description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.top, 2)
                }

                if !metadataItems.isEmpty {
                    Text(metadataItems.joined(separator: " · "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            actions()
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private var horizontalContent: some View {
        HStack(alignment: .bottom, spacing: 24) {
            artwork()
                .frame(width: 176, height: 176)
                .shadow(color: .black.opacity(0.24), radius: 20, y: 10)

            VStack(alignment: .leading, spacing: 8) {
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                }

                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .default))
                    .lineLimit(2)

                subtitle()

                if let description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !metadataItems.isEmpty {
                    Text(metadataItems.joined(separator: " · "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                actions()
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Primary prominent hero play button styled with Liquid Glass tint and crisp contrast.
struct HeroPrimaryActionButton: View {
    let title: String
    let systemImage: String
    var accentColor: Color = .green
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            HapticFeedbackManager.playPause(willPlay: true)
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(minWidth: 112)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
        }
        .buttonStyle(NeoifyPressScaleButtonStyle())
        .neoifyGlassPill(tint: accentColor.opacity(0.34), interactive: true)
        .neoifyHoverScale(1.03)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
    }
}

/// Secondary hero button (Shuffle / Favorite / Follow) matching Apple Music's dual-button rhythm.
struct HeroSecondaryActionButton: View {
    let title: String
    let systemImage: String
    var isActive: Bool = false
    var accentColor: Color = .green
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isActive ? accentColor : .primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 100)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
        }
        .buttonStyle(NeoifyPressScaleButtonStyle())
        .neoifyGlassPill(tint: isActive ? accentColor.opacity(0.18) : nil, interactive: true)
        .neoifyHoverScale(1.03)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
    }
}
