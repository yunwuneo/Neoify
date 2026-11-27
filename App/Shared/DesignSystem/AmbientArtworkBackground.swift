import NeoifyCore
import SwiftUI

extension NeoifyCore.RGBColor {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

extension ArtworkPalette {
    /// Readable interactive accent color adapted for the active color scheme.
    func resolvedAccentColor(for colorScheme: ColorScheme, dynamicEnabled: Bool = true) -> Color {
        guard dynamicEnabled else { return .green }
        return accent.tunedForAccent(isDarkMode: colorScheme == .dark).swiftUIColor
    }

    func resolvedDominantGlow(for colorScheme: ColorScheme, dynamicEnabled: Bool = true) -> Color {
        let source = dynamicEnabled ? dominant : ArtworkPalette.defaultSpotify.dominant
        return source.tunedForAmbient(isDarkMode: colorScheme == .dark).swiftUIColor
    }

    func resolvedSecondaryGlow(for colorScheme: ColorScheme, dynamicEnabled: Bool = true) -> Color {
        let source = dynamicEnabled ? secondary : ArtworkPalette.defaultSpotify.secondary
        return source.tunedForAmbient(isDarkMode: colorScheme == .dark).swiftUIColor
    }

    func resolvedAmbientBase(for colorScheme: ColorScheme, dynamicEnabled: Bool = true) -> Color {
        let source = dynamicEnabled ? dominant : ArtworkPalette.defaultSpotify.dominant
        return source.tunedForAmbientBase(isDarkMode: colorScheme == .dark).swiftUIColor
    }
}

/// Dynamic, softly breathing MeshGradient atmospheric backdrop driven by album artwork colors.
/// Automatically adapts to Light/Dark Mode, respects Accessibility Reduce Motion, and degrades
/// gracefully to Neoify's signature emerald glow when dynamic theming is disabled.
struct AmbientArtworkBackground: View {
    enum Intensity {
        /// Full-screen Now Playing & Lyrics atmosphere.
        case immersive
        /// Seamless edge-to-edge editorial top wash fading cleanly into the page canvas.
        case editorialHero
        /// Subtle top wash for cards and contained headers.
        case header
        /// Compact glow suited for macOS MenuBarExtra popover.
        case compact
        /// Gentle ambient canvas for Onboarding.
        case onboarding
    }

    let palette: ArtworkPalette
    var isPlaying: Bool = false
    var intensity: Intensity = .immersive

    @AppStorage(NeoifyPreferencesKey.dynamicAmbientEnabled) private var dynamicAmbientEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var effectivePalette: ArtworkPalette {
        dynamicAmbientEnabled ? palette : .defaultSpotify
    }

    private var shouldAnimateMesh: Bool {
        !reduceMotion && isPlaying && (intensity == .immersive || intensity == .onboarding)
    }

    var body: some View {
        Group {
            if shouldAnimateMesh {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate * 0.18
                    meshCanvas(phase: t)
                }
            } else {
                meshCanvas(phase: 0)
            }
        }
        .mask {
            if intensity == .editorialHero {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black.opacity(0.82), location: 0.52),
                        .init(color: .black.opacity(0.28), location: 0.80),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                Rectangle()
            }
        }
        .animation(.easeInOut(duration: 0.85), value: effectivePalette)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func meshCanvas(phase: Double) -> some View {
        let isDark = colorScheme == .dark
        let primary = effectivePalette.resolvedDominantGlow(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
        let secondary = effectivePalette.resolvedSecondaryGlow(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
        let accent = effectivePalette.resolvedAccentColor(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)
        let base = effectivePalette.resolvedAmbientBase(for: colorScheme, dynamicEnabled: dynamicAmbientEnabled)

        let dx = Float(sin(phase) * 0.08)
        let dy = Float(cos(phase * 0.78) * 0.07)
        let dx2 = Float(cos(phase * 0.62) * 0.07)
        let dy2 = Float(sin(phase * 0.86) * 0.08)

        let points: [SIMD2<Float>] = [
            SIMD2(0.0, 0.0), SIMD2(0.5 + dx * 0.5, 0.0), SIMD2(1.0, 0.0),
            SIMD2(0.0, 0.5 + dy * 0.5), SIMD2(0.5 + dx, 0.46 + dy), SIMD2(1.0, 0.5 - dy2 * 0.5),
            SIMD2(0.0, 1.0), SIMD2(0.5 - dx2 * 0.5, 1.0), SIMD2(1.0, 1.0)
        ]

        let meshColors: [Color] = [
            primary.opacity(opacityScale * 0.78),
            accent.opacity(opacityScale * 0.46),
            secondary.opacity(opacityScale * 0.68),

            secondary.opacity(opacityScale * 0.56),
            primary.opacity(opacityScale * 0.52),
            base.opacity(opacityScale * 0.74),

            base.opacity(opacityScale * 0.90),
            secondary.opacity(opacityScale * 0.34),
            base.opacity(opacityScale * 0.95)
        ]

        ZStack {
            MeshGradient(
                width: 3,
                height: 3,
                points: points,
                colors: meshColors,
                smoothsColors: true
            )

            // Vertical readability veil so text, fluid sliders, and Liquid Glass controls stay crisp.
            LinearGradient(
                colors: isDark
                    ? [Color.black.opacity(scrimTopOpacity), Color.black.opacity(scrimBottomOpacity)]
                    : [Color.white.opacity(scrimTopOpacity), Color.white.opacity(scrimBottomOpacity)],
                startPoint: .top,
                endPoint: .bottom
            )

            // Subtle radial spotlight behind the upper-center focal stage
            if intensity == .immersive {
                RadialGradient(
                    colors: [
                        accent.opacity(isDark ? 0.14 : 0.10),
                        Color.clear
                    ],
                    center: .init(x: 0.5, y: 0.30),
                    startRadius: 20,
                    endRadius: 360
                )
            }
        }
    }

    private var opacityScale: Double {
        let isDark = colorScheme == .dark
        switch intensity {
        case .immersive:
            return isDark ? 0.92 : 0.48
        case .editorialHero:
            return isDark ? 0.80 : 0.42
        case .header:
            return isDark ? 0.68 : 0.36
        case .compact:
            return isDark ? 0.55 : 0.28
        case .onboarding:
            return isDark ? 0.64 : 0.34
        }
    }

    private var scrimTopOpacity: Double {
        let isDark = colorScheme == .dark
        switch intensity {
        case .immersive:
            return isDark ? 0.20 : 0.36
        case .editorialHero:
            return isDark ? 0.14 : 0.24
        case .header:
            return isDark ? 0.18 : 0.38
        case .compact:
            return isDark ? 0.24 : 0.45
        case .onboarding:
            return isDark ? 0.26 : 0.40
        }
    }

    private var scrimBottomOpacity: Double {
        let isDark = colorScheme == .dark
        switch intensity {
        case .immersive:
            return isDark ? 0.64 : 0.68
        case .editorialHero:
            return isDark ? 0.36 : 0.46
        case .header:
            return isDark ? 0.52 : 0.72
        case .compact:
            return isDark ? 0.62 : 0.76
        case .onboarding:
            return isDark ? 0.60 : 0.68
        }
    }
}

extension View {
    /// Automatically extracts and caches the artwork palette whenever `url` changes.
    func trackArtworkPalette(url: URL?, store: ArtworkPaletteStore) -> some View {
        task(id: url?.absoluteString) {
            await store.loadPalette(for: url)
        }
    }
}
