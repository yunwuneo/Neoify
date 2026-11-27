import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import NeoifyCore

@Suite("Phase 4 — Dynamic Artwork Palette, Cache & Keyboard Playback Controls")
struct Phase4FeaturesTests {
    @Test("RGBColor converts HSL round-trip and tunes readable ambient/accent variants")
    func rgbColorHSLAndTuning() {
        let emerald = RGBColor(red: 0.12, green: 0.78, blue: 0.36)
        let (h, s, l) = emerald.hsl
        let reconstructed = RGBColor(hue: h, saturation: s, lightness: l)

        #expect(abs(reconstructed.red - emerald.red) < 0.01)
        #expect(abs(reconstructed.green - emerald.green) < 0.01)
        #expect(abs(reconstructed.blue - emerald.blue) < 0.01)

        let darkAccent = emerald.tunedForAccent(isDarkMode: true)
        let lightAccent = emerald.tunedForAccent(isDarkMode: false)
        #expect(darkAccent.hsl.lightness >= 0.54)
        #expect(lightAccent.hsl.lightness <= 0.50)

        let darkAmbient = emerald.tunedForAmbient(isDarkMode: true)
        let lightAmbient = emerald.tunedForAmbient(isDarkMode: false)
        #expect(darkAmbient.hsl.lightness <= 0.45)
        #expect(lightAmbient.hsl.lightness >= 0.60)

        // Grayscale colors stay refined neutral without inventing fake saturation.
        let gray = RGBColor(red: 0.5, green: 0.5, blue: 0.5)
        #expect(gray.tunedForAccent(isDarkMode: true).hsl.saturation < 0.1)
    }

    @Test("ArtworkPaletteExtractor extracts distinct dominant and secondary hues from two-tone artwork")
    func paletteExtractorTwoToneArtwork() throws {
        // 70% vivid crimson left, 30% rich cobalt blue right
        let pngData = try makeTestPNG(width: 120, height: 120) { ctx, width, height in
            ctx.setFillColor(red: 0.88, green: 0.16, blue: 0.24, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: Int(Double(width) * 0.7), height: height))

            ctx.setFillColor(red: 0.14, green: 0.38, blue: 0.90, alpha: 1.0)
            ctx.fill(CGRect(x: Int(Double(width) * 0.7), y: 0, width: width, height: height))
        }

        let palette = try #require(ArtworkPaletteExtractor.extract(from: pngData))
        // Dominant should lean strongly red
        #expect(palette.dominant.red > 0.65)
        #expect(palette.dominant.red > palette.dominant.blue + 0.3)

        // Secondary should pick the contrasting blue region
        #expect(palette.secondary.blue > 0.60)
        #expect(palette.secondary.blue > palette.secondary.red + 0.3)
        #expect(palette.dominant.perceptualDistance(to: palette.secondary) > 0.4)
    }

    @Test("ArtworkPaletteExtractor handles monochrome artwork and invalid bytes gracefully")
    func paletteExtractorMonochromeAndInvalidData() throws {
        #expect(ArtworkPaletteExtractor.extract(from: Data()) == nil)
        #expect(ArtworkPaletteExtractor.extract(from: Data("not-an-image".utf8)) == nil)

        let monoPNG = try makeTestPNG(width: 64, height: 64) { ctx, width, height in
            ctx.setFillColor(red: 0.18, green: 0.18, blue: 0.18, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }

        let palette = try #require(ArtworkPaletteExtractor.extract(from: monoPNG))
        #expect(palette.dominant.red >= 0.0 && palette.dominant.red <= 1.0)
        #expect(palette.accent.hsl.saturation < 0.12)
    }

    @Test("ArtworkPaletteStore reuses disk cache, deduplicates in-flight fetches, and enforces LRU capacity")
    @MainActor
    func artworkPaletteStoreCachingAndLRU() async throws {
        let redPNG = try makeTestPNG(width: 48, height: 48) { ctx, w, h in
            ctx.setFillColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let bluePNG = try makeTestPNG(width: 48, height: 48) { ctx, w, h in
            ctx.setFillColor(red: 0.15, green: 0.45, blue: 0.92, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        let diskStore = InMemoryWidgetSnapshotStore()
        let cachedURL = URL(string: "https://img.example/cached-blue.png")!
        diskStore.saveArtworkData(bluePNG, for: cachedURL.absoluteString)

        let httpClient = MockHTTPClient { _, _ in
            HTTPResponse(statusCode: 200, headers: [:], body: redPNG)
        }

        let store = ArtworkPaletteStore(
            httpClient: httpClient,
            widgetSnapshotStore: diskStore,
            maxEntries: 4
        )

        // 1. Disk cache hit makes zero HTTP requests.
        let cachedPalette = await store.loadPalette(for: cachedURL)
        #expect(cachedPalette.dominant.blue > 0.65)
        #expect(await httpClient.requests().isEmpty)

        // 2. Concurrent fetches for the same network URL share one HTTP call.
        let remoteURL1 = URL(string: "https://img.example/art-1.png")!
        async let first = store.loadPalette(for: remoteURL1)
        async let second = store.loadPalette(for: remoteURL1)
        let (p1, p2) = await (first, second)
        #expect(p1 == p2)
        #expect(p1.dominant.red > 0.65)
        #expect(await httpClient.requests().count == 1)

        // 3. Evicts oldest entry when exceeding maxEntries (4).
        for idx in 2 ... 5 {
            let url = URL(string: "https://img.example/art-\(idx).png")!
            _ = await store.loadPalette(for: url)
        }
        #expect(store.palettesByURL.count == 4)
        #expect(store.hasCachedPalette(for: cachedURL) == false)
        #expect(store.hasCachedPalette(for: URL(string: "https://img.example/art-5.png")!) == true)
    }

    @Test("PlayerStore supports relative seek, stepped volume adjustments, and mute restoration")
    @MainActor
    func playerStoreKeyboardOrientedControls() async throws {
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let clock = TestClock()

        let track = SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Around the World", durationMs: 240_000)
        let device = PlaybackDevice(id: "d1", isActive: true, name: "Studio Mac", type: "Computer", volumePercent: 60, supportsVolume: true)
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            progressMs: 120_000,
            isPlaying: false,
            item: track
        )))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock,
            timing: PlayerStore.TimingConfiguration(
                playingPollInterval: .seconds(6),
                pausedPollInterval: .seconds(25),
                trackEndBuffer: .milliseconds(500),
                controlDebounce: .milliseconds(10),
                reconciliationDelay: .seconds(60)
            )
        )

        await store.refreshPlaybackState()

        // Relative seek forward +10s
        store.seekRelative(byMilliseconds: 10_000)
        #expect(store.interpolatedProgressMs() == 130_000)

        // Relative seek past upper bound clamps to durationMs
        store.seekRelative(byMilliseconds: 500_000)
        #expect(store.interpolatedProgressMs() == 240_000)

        // Relative seek past 0 clamps to 0
        store.seekRelative(byMilliseconds: -500_000)
        #expect(store.interpolatedProgressMs() == 0)

        // Wait for debounced seek to fire
        try await Task.sleep(for: .milliseconds(40))
        #expect(await playerService.seekCalls.last == 0)

        // Stepped volume up (+10%) and clamp at 100
        store.adjustVolume(by: 10)
        #expect(store.volumePercent == 70)
        #expect(store.isMuted == false)

        // Mute saves 70% and drops to 0%
        store.toggleMute()
        #expect(store.volumePercent == 0)
        #expect(store.isMuted == true)

        // Unmute restores previous 70%
        store.toggleMute()
        #expect(store.volumePercent == 70)
        #expect(store.isMuted == false)

        try await Task.sleep(for: .milliseconds(40))
        #expect(await playerService.volumeCalls.last == 70)
    }

    @Test("PlayerStore playContextShuffled starts context playback and enables shuffle")
    @MainActor
    func playerStorePlayContextShuffled() async {
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let clock = TestClock()

        let device = PlaybackDevice(id: "d1", isActive: true, name: "Studio Mac", type: "Computer", volumePercent: 60, supportsVolume: true)
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            shuffleState: false,
            progressMs: 0,
            isPlaying: false,
            item: nil
        )))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock,
            timing: PlayerStore.TimingConfiguration(
                playingPollInterval: .seconds(6),
                pausedPollInterval: .seconds(25),
                trackEndBuffer: .milliseconds(500),
                controlDebounce: .milliseconds(10),
                reconciliationDelay: .seconds(60)
            )
        )

        await store.refreshPlaybackState()
        #expect(store.shuffleEnabled == false)

        await store.playContextShuffled(contextURI: "spotify:playlist:test123")
        #expect(await playerService.playCalls == 1)
        #expect(await playerService.shuffleCalls == [true])
        #expect(store.shuffleEnabled == true)
    }

    private func makeTestPNG(
        width: Int,
        height: Int,
        draw: (CGContext, Int, Int) -> Void
    ) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        draw(context, width, height)
        let cgImage = try #require(context.makeImage())

        let buffer = NSMutableData()
        let dest = try #require(
            CGImageDestinationCreateWithData(buffer as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(dest, cgImage, nil)
        #expect(CGImageDestinationFinalize(dest))
        return buffer as Data
    }
}
