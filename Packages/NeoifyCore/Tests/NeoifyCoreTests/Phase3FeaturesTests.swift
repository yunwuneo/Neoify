import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import NeoifyCore

@Suite("Phase 3 — Album/Artist Catalog & WidgetKit Support")
struct Phase3FeaturesTests {
    @Test("Catalog endpoints follow 2026 Development Mode paths and artistAlbums limit <= 10")
    func catalogEndpointsCompliance() throws {
        let albumReq = try SpotifyEndpoint.album(id: "alb_1").makeURLRequest(accessToken: "tok")
        #expect(albumReq.method == .get)
        #expect(albumReq.url.path == "/v1/albums/alb_1")

        let albumTracksReq = try SpotifyEndpoint.albumTracks(albumID: "alb_1", limit: 100, offset: 50).makeURLRequest(accessToken: "tok")
        let albumTracksComps = URLComponents(url: albumTracksReq.url, resolvingAgainstBaseURL: false)
        #expect(albumTracksReq.url.path == "/v1/albums/alb_1/tracks")
        #expect(albumTracksComps?.queryItems?.first(where: { $0.name == "limit" })?.value == "50")
        #expect(albumTracksComps?.queryItems?.first(where: { $0.name == "offset" })?.value == "50")

        let artistReq = try SpotifyEndpoint.artist(id: "art_1").makeURLRequest(accessToken: "tok")
        #expect(artistReq.url.path == "/v1/artists/art_1")

        let artistAlbumsReq = try SpotifyEndpoint.artistAlbums(
            artistID: "art_1",
            includeGroups: [.album, .single],
            limit: 50,
            offset: 0
        ).makeURLRequest(accessToken: "tok")
        let artistAlbumsComps = URLComponents(url: artistAlbumsReq.url, resolvingAgainstBaseURL: false)
        #expect(artistAlbumsReq.url.path == "/v1/artists/art_1/albums")
        #expect(artistAlbumsComps?.queryItems?.first(where: { $0.name == "limit" })?.value == "10")
        #expect(artistAlbumsComps?.queryItems?.first(where: { $0.name == "include_groups" })?.value == "album,single")
    }

    @Test("SpotifyAlbumDetail tolerates cropped 2026 payload and enriches simplified tracks with parent album")
    func albumDetailDecodingAndTrackEnrichment() throws {
        let json = """
        {
          "id": "alb_ram",
          "uri": "spotify:album:alb_ram",
          "name": "Random Access Memories",
          "album_type": "album",
          "total_tracks": 13,
          "release_date": "2013-05-17",
          "images": [{ "url": "https://img.example/ram.jpg", "width": 640, "height": 640 }],
          "artists": [{ "id": "art_dp", "name": "Daft Punk", "uri": "spotify:artist:art_dp" }],
          "tracks": {
            "items": [
              {
                "id": "t1",
                "uri": "spotify:track:t1",
                "name": "Give Life Back to Music",
                "duration_ms": 274000,
                "track_number": 1,
                "disc_number": 1,
                "artists": [{ "id": "art_dp", "name": "Daft Punk", "uri": "spotify:artist:art_dp" }]
              }
            ],
            "total": 13,
            "limit": 1,
            "offset": 0
          }
        }
        """

        let detail = try JSONDecoder().decode(SpotifyAlbumDetail.self, from: Data(json.utf8))
        #expect(detail.id == "alb_ram")
        #expect(detail.label == nil)
        #expect(detail.copyrights == nil)
        #expect(detail.asAlbum.releaseYear == "2013")
        #expect(detail.asAlbum.localizedAlbumType == "专辑")
        #expect(detail.tracks?.hasMore == true)

        let enriched = detail.enrichedTracks
        #expect(enriched.count == 1)
        #expect(enriched.first?.album?.id == "alb_ram")
        #expect(enriched.first?.artworkURL?.absoluteString == "https://img.example/ram.jpg")
    }

    @Test("CatalogStore loads album, paginates tracks, and fetches artist discography with 2026 search tracks")
    @MainActor
    func catalogStoreAlbumAndArtistFlows() async {
        actor StubCatalogService: CatalogServicing {
            private(set) var albumCalls = 0
            private(set) var albumTracksCalls = 0
            private(set) var artistCalls = 0
            private(set) var artistAlbumsOffsets: [Int] = []

            func fetchAlbum(id: String) async throws -> SpotifyAlbumDetail {
                albumCalls += 1
                return SpotifyAlbumDetail(
                    id: id,
                    name: "Discovery",
                    uri: "spotify:album:\(id)",
                    albumType: "album",
                    totalTracks: 2,
                    releaseDate: "2001-03-12",
                    images: [SpotifyImage(url: "https://img.example/disc.jpg")],
                    artists: [SpotifyArtist(id: "art_1", name: "Daft Punk", uri: "spotify:artist:art_1")],
                    tracks: SpotifyPaging(
                        items: [SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "One More Time", durationMs: 320_000, trackNumber: 1)],
                        limit: 1,
                        offset: 0,
                        total: 2
                    )
                )
            }

            func fetchAlbumTracks(albumID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyTrack> {
                albumTracksCalls += 1
                return SpotifyPaging(
                    items: [SpotifyTrack(id: "t2", uri: "spotify:track:t2", name: "Aerodynamic", durationMs: 212_000, trackNumber: 2)],
                    limit: limit,
                    offset: offset,
                    total: 2
                )
            }

            func fetchArtist(id: String) async throws -> SpotifyArtist {
                artistCalls += 1
                return SpotifyArtist(
                    id: id,
                    name: "Daft Punk",
                    uri: "spotify:artist:\(id)",
                    images: [SpotifyImage(url: "https://img.example/dp.jpg")],
                    genres: ["french house", "electronic"],
                    followers: SpotifyFollowers(total: 10_000_000)
                )
            }

            func fetchArtistAlbums(
                artistID: String,
                includeGroups: [SpotifyArtistAlbumGroup],
                limit: Int,
                offset: Int
            ) async throws -> SpotifyPaging<SpotifyAlbum> {
                artistAlbumsOffsets.append(offset)
                if offset == 0 {
                    return SpotifyPaging(
                        items: [SpotifyAlbum(id: "a1", name: "Discovery", uri: "spotify:album:a1", albumType: "album")],
                        limit: limit,
                        offset: 0,
                        total: 2
                    )
                }
                return SpotifyPaging(
                    items: [
                        SpotifyAlbum(id: "a1", name: "Discovery", uri: "spotify:album:a1", albumType: "album"),
                        SpotifyAlbum(id: "a2", name: "Homework", uri: "spotify:album:a2", albumType: "album")
                    ],
                    limit: limit,
                    offset: offset,
                    total: 2
                )
            }
        }

        actor StubSearchService: SearchServicing {
            private(set) var lastQuery: String?

            func search(
                query: String,
                types: [SpotifySearchType],
                limit: Int,
                offset: Int
            ) async throws -> SpotifySearchResponse {
                lastQuery = query
                return SpotifySearchResponse(tracks: [
                    SpotifyTrack(
                        id: "t_match",
                        uri: "spotify:track:t_match",
                        name: "Harder, Better, Faster, Stronger",
                        artists: [SpotifyArtist(id: "art_1", name: "Daft Punk")]
                    ),
                    SpotifyTrack(
                        id: "t_other",
                        uri: "spotify:track:t_other",
                        name: "Unrelated Cover",
                        artists: [SpotifyArtist(id: "art_99", name: "Cover Band")]
                    )
                ])
            }
        }

        let catalogService = StubCatalogService()
        let searchService = StubSearchService()
        let store = CatalogStore(catalogService: catalogService, searchService: searchService)

        // Album load & pagination
        let initialURIs = await store.loadAlbum(id: "alb_disc")
        #expect(initialURIs.contains("spotify:track:t1"))
        #expect(initialURIs.contains("spotify:album:alb_disc"))
        #expect(store.albumTracksByID["alb_disc"]?.first?.artworkURL?.absoluteString == "https://img.example/disc.jpg")
        #expect(store.albumTracksHasMoreByID["alb_disc"] == true)

        // Cache hit on second load
        _ = await store.loadAlbum(id: "alb_disc")
        #expect(await catalogService.albumCalls == 1)

        // Load more tracks
        let moreURIs = await store.loadMoreAlbumTracks(albumID: "alb_disc")
        #expect(moreURIs == ["spotify:track:t2"])
        #expect(store.albumTracksByID["alb_disc"]?.count == 2)
        #expect(store.albumTracksHasMoreByID["alb_disc"] == false)

        // Artist load with 2026 search-backed representative tracks
        let artistURIs = await store.loadArtist(id: "art_1")
        #expect(artistURIs.contains("spotify:track:t_match"))
        #expect(artistURIs.contains("spotify:artist:art_1"))
        #expect(store.artistTracksByID["art_1"]?.map(\.id) == ["t_match"])
        #expect(await searchService.lastQuery == "artist:\"Daft Punk\"")
        #expect(store.artistAlbumsHasMoreByID["art_1"] == true)

        // Paginate artist albums with deduplication
        await store.loadMoreArtistAlbums(artistID: "art_1")
        #expect(store.artistAlbumsByID["art_1"]?.map(\.id) == ["a1", "a2"])
        #expect(store.artistAlbumsHasMoreByID["art_1"] == false)
    }

    @Test("WidgetPlaybackSnapshot interpolates progress, computes timer ranges, and persists via SharedWidgetSnapshotStore")
    func widgetSnapshotInterpolationAndPersistence() throws {
        let baseDate = Date(timeIntervalSince1970: 1_780_000_000)
        let playingSnapshot = WidgetPlaybackSnapshot(
            isAuthenticated: true,
            trackID: "t1",
            trackURI: "spotify:track:t1",
            trackName: "Digital Love",
            artistNames: "Daft Punk",
            albumTitle: "Discovery",
            artworkURLString: "https://img.example/cover.jpg",
            isPlaying: true,
            isCurrentTrackSaved: true,
            deviceID: "dev1",
            deviceName: "Studio Mac",
            progressMs: 60_000,
            durationMs: 300_000,
            isNoActiveDevice: false,
            updatedAt: baseDate
        )

        #expect(playingSnapshot.estimatedProgressMs(at: baseDate.addingTimeInterval(15)) == 75_000)
        #expect(playingSnapshot.estimatedProgressMs(at: baseDate.addingTimeInterval(500)) == 300_000)
        #expect(abs(playingSnapshot.progressFraction(at: baseDate.addingTimeInterval(15)) - 0.25) < 0.0001)

        let range = try #require(playingSnapshot.playbackDateRange(at: baseDate.addingTimeInterval(15)))
        #expect(abs(range.upperBound.timeIntervalSince(range.lowerBound) - 300.0) < 0.01)

        let paused = playingSnapshot.withUpdatedControl(isPlaying: false, progressMs: 60_000, updatedAt: baseDate)
        #expect(paused.estimatedProgressMs(at: baseDate.addingTimeInterval(30)) == 60_000)
        #expect(paused.playbackDateRange(at: baseDate.addingTimeInterval(30)) == nil)

        // Disk persistence round-trip
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NeoifyWidgetTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let diskStore = SharedWidgetSnapshotStore(appGroupID: nil, directoryURL: tempDir)
        diskStore.saveSnapshot(playingSnapshot)
        #expect(diskStore.loadSnapshot() == playingSnapshot)

        let fakeImage = Data([0x89, 0x50, 0x4E, 0x47])
        diskStore.saveArtworkData(fakeImage, for: "https://img.example/cover.jpg")
        #expect(diskStore.loadArtworkData(for: "https://img.example/cover.jpg") == fakeImage)
        #expect(diskStore.loadArtworkData(for: "https://img.example/other.jpg") == nil)
    }

    @Test("PlayerStore publishes widget snapshots and throttles redundant timeline reloads")
    @MainActor
    func playerStorePublishesWidgetSnapshotsWithThrottling() async {
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let clock = TestClock()
        let snapshotStore = InMemoryWidgetSnapshotStore()

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func increment() { lock.withLock { count += 1 } }
            func value() -> Int { lock.withLock { count } }
        }
        let reloadCounter = Counter()

        let track = SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Veridis Quo", durationMs: 345_000)
        let device = PlaybackDevice(id: "d1", isActive: true, name: "MacBook Pro", type: "Computer")
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            progressMs: 10_000,
            isPlaying: true,
            item: track
        )))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock,
            widgetSnapshotStore: snapshotStore,
            onWidgetSnapshotChanged: { reloadCounter.increment() }
        )

        await store.refreshPlaybackState()
        #expect(snapshotStore.loadSnapshot()?.trackName == "Veridis Quo")
        #expect(snapshotStore.loadSnapshot()?.isPlaying == true)
        #expect(reloadCounter.value() == 1)

        // Advance 6 seconds with matching progress: should NOT trigger redundant WidgetCenter reload.
        clock.advance(by: .seconds(6))
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            progressMs: 16_000,
            isPlaying: true,
            item: track
        )))
        await store.refreshPlaybackState()
        #expect(reloadCounter.value() == 1)

        // Toggle play/pause MUST immediately publish & trigger reload.
        await store.togglePlayPause()
        #expect(snapshotStore.loadSnapshot()?.isPlaying == false)
        #expect(reloadCounter.value() == 2)

        // Sign-out / clearState publishes unauthenticated snapshot.
        store.clearState()
        #expect(snapshotStore.loadSnapshot()?.isAuthenticated == false)
        #expect(reloadCounter.value() == 3)
    }

    @Test("WidgetPlaybackController respects 429 cooldown, caches fresh snapshots, and handles control intents")
    func widgetPlaybackControllerControlsAndRateLimit() async throws {
        let keychain = InMemoryKeychainStore()
        try keychain.writeString("1234567890abcdef1234567890abcdef", for: .userClientID)
        try keychain.writeCodable(
            AuthTokens(
                accessToken: "valid_token",
                refreshToken: "refresh_token",
                tokenType: "Bearer",
                expiresAt: Date(timeIntervalSince1970: 1_900_000_000),
                scope: nil
            ),
            for: .authTokens
        )

        let httpClient = MockHTTPClient { _, _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data())
        }
        let authManager = AuthManager(
            httpClient: httpClient,
            keychain: keychain,
            clientIDConfig: ClientIDConfiguration(keychain: keychain, buildDefaultProvider: { nil })
        )
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let clock = TestClock()
        let snapshotStore = InMemoryWidgetSnapshotStore()

        let track = SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Voyager", durationMs: 227_000)
        let device = PlaybackDevice(id: "d1", isActive: true, name: "iPhone", type: "Smartphone")
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            progressMs: 20_000,
            isPlaying: true,
            item: track
        )))

        let controller = WidgetPlaybackController(
            authManager: authManager,
            playerService: playerService,
            libraryService: libraryService,
            httpClient: httpClient,
            snapshotStore: snapshotStore,
            clock: clock,
            reconciliationDelay: .milliseconds(5)
        )

        // Initial refresh fetches from API.
        let first = await controller.refreshSnapshotIfNeeded(maxAgeSeconds: 60)
        #expect(first.trackName == "Voyager")
        #expect(first.isPlaying == true)
        #expect(await playerService.fetchStateCalls == 1)

        // Second refresh within 60s reuses cache without hitting Spotify API.
        let cached = await controller.refreshSnapshotIfNeeded(maxAgeSeconds: 60)
        #expect(cached.trackName == "Voyager")
        #expect(await playerService.fetchStateCalls == 1)

        // Toggle favorite calls LibraryService and persists snapshot.
        let favorited = await controller.toggleFavorite()
        #expect(favorited.isCurrentTrackSaved == true)
        #expect(await libraryService.savedCalls == [["spotify:track:t1"]])

        // Toggle pause calls PlayerService.pause and reconciles state.
        await playerService.setPlaybackState(.success(PlaybackState(
            device: device,
            progressMs: 21_000,
            isPlaying: false,
            item: track
        )))
        let paused = await controller.togglePlayPause()
        #expect(await playerService.pauseCalls == 1)
        #expect(paused.isPlaying == false)

        // Rate limit cooldown blocks further API calls until expiry.
        let cooldown = clock.wallNow().addingTimeInterval(30)
        snapshotStore.saveSnapshot(paused.withUpdatedControl(rateLimitCooldownUntil: cooldown, updatedAt: clock.wallNow()))
        let callsBefore = await playerService.fetchStateCalls
        let throttled = await controller.refreshSnapshotIfNeeded(maxAgeSeconds: 0, force: true)
        #expect(throttled.isRateLimited(at: clock.wallNow()) == true)
        #expect(await playerService.fetchStateCalls == callsBefore)
    }

    @Test("NeoifyDeepLink parses widget/control URLs and ignores OAuth callback")
    func deepLinkParsing() {
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://now-playing")!) == .openNowPlaying)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://open")!) == .openApp)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://control/toggle-play-pause")!) == .togglePlayPause)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://control/next")!) == .skipToNext)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://control/previous")!) == .skipToPrevious)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://control/toggle-favorite")!) == .toggleFavorite)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://control/refresh")!) == .refreshPlayback)
        #expect(NeoifyDeepLink.parse(URL(string: "neoify://callback?code=xyz&state=123")!) == nil)
    }

    @Test("Predictive timeline snapshots advance through queued tracks and bypass stale fast-path after track end")
    func predictiveQueueTimelineAndTrackEndRefresh() async throws {
        let baseDate = Date(timeIntervalSince1970: 1_780_000_000)
        let current = WidgetPlaybackSnapshot(
            isAuthenticated: true,
            trackID: "t1",
            trackURI: "spotify:track:t1",
            trackName: "Song A",
            artistNames: "Artist A",
            artworkURLString: "https://img.example/a-300.jpg",
            isPlaying: true,
            progressMs: 170_000,
            durationMs: 200_000,
            repeatMode: .off,
            upcomingTracks: [
                WidgetUpcomingTrack(
                    trackID: "t2",
                    trackURI: "spotify:track:t2",
                    trackName: "Song B",
                    artistNames: "Artist B",
                    artworkURLString: "https://img.example/b-300.jpg",
                    durationMs: 180_000
                )
            ],
            updatedAt: baseDate
        )

        #expect(current.hasTrackEnded(at: baseDate.addingTimeInterval(20)) == false)
        #expect(current.hasTrackEnded(at: baseDate.addingTimeInterval(31)) == true)

        let predicted = current.predictedTimelineSnapshots(from: baseDate)
        #expect(predicted.count == 2)
        #expect(predicted[0].snapshot.trackName == "Song A")
        #expect(predicted[1].snapshot.trackName == "Song B")
        #expect(abs(predicted[1].date.timeIntervalSince(baseDate) - 30.0) < 0.01)

        // Verify track-end bypasses maxAgeSeconds fast-path AND downloads missing artwork in loadTimelinePayload
        let keychain = InMemoryKeychainStore()
        try keychain.writeString("1234567890abcdef1234567890abcdef", for: .userClientID)
        try keychain.writeCodable(
            AuthTokens(
                accessToken: "valid_token",
                refreshToken: "refresh_token",
                expiresAt: baseDate.addingTimeInterval(3600)
            ),
            for: .authTokens
        )

        let fakeJPEG = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let httpClient = MockHTTPClient { _, _ in
            HTTPResponse(statusCode: 200, headers: [:], body: fakeJPEG)
        }
        let authManager = AuthManager(
            httpClient: httpClient,
            keychain: keychain,
            clientIDConfig: ClientIDConfiguration(keychain: keychain, buildDefaultProvider: { nil })
        )
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let clock = TestClock(wallNow: baseDate)
        let snapshotStore = InMemoryWidgetSnapshotStore(initialSnapshot: current)

        let nextTrack = SpotifyTrack(
            id: "t2",
            uri: "spotify:track:t2",
            name: "Song B",
            durationMs: 180_000,
            album: SpotifyAlbum(
                name: "Album B",
                images: [
                    SpotifyImage(url: "https://img.example/b-640.jpg", width: 640, height: 640),
                    SpotifyImage(url: "https://img.example/b-300.jpg", width: 300, height: 300)
                ]
            )
        )
        #expect(nextTrack.widgetArtworkURL?.absoluteString == "https://img.example/b-300.jpg")

        await playerService.setPlaybackState(.success(PlaybackState(
            progressMs: 5_000,
            isPlaying: true,
            item: nextTrack
        )))

        let controller = WidgetPlaybackController(
            authManager: authManager,
            playerService: playerService,
            libraryService: libraryService,
            httpClient: httpClient,
            snapshotStore: snapshotStore,
            clock: clock
        )

        // Even while within maxAgeSeconds (10s < 60s), fast-path must STILL populate artwork in payload.
        clock.advance(by: .seconds(10))
        let fastPayload = await controller.loadTimelinePayload(maxAgeSeconds: 60)
        #expect(fastPayload.snapshot.trackName == "Song A")
        #expect(fastPayload.artworkData(for: fastPayload.snapshot) == fakeJPEG)
        #expect(await playerService.fetchStateCalls == 0)

        // Advance 25s more (total 35s > 30s remaining, still < 60s maxAge): track ended, MUST call Spotify API!
        clock.advance(by: .seconds(25))
        let refreshedPayload = await controller.loadTimelinePayload(maxAgeSeconds: 60)
        #expect(refreshedPayload.snapshot.trackName == "Song B")
        #expect(refreshedPayload.artworkData(for: refreshedPayload.snapshot) == fakeJPEG)
        #expect(await playerService.fetchStateCalls == 1)
    }

    @Test("WidgetArtworkDownsampler scales oversized images to WidgetKit-safe JPEG thumbnails")
    func widgetArtworkDownsamplerResizesLargeImage() throws {
        // Generate an in-memory 640x640 PNG.
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil,
            width: 640,
            height: 640,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.1, green: 0.7, blue: 0.3, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 640))
        let cgImage = try #require(context.makeImage())

        let pngBuffer = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(pngBuffer as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        #expect(CGImageDestinationFinalize(dest))

        let thumbData = try #require(WidgetArtworkDownsampler.makeWidgetThumbnailData(from: pngBuffer as Data, maxPixelSize: 300))
        let source = try #require(CGImageSourceCreateWithData(thumbData as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width <= 300)
        #expect(decoded.height <= 300)
    }
}
