import Foundation
import Testing
@testable import NeoifyCore

private actor MockScrobbleService: ScrobbleServicing {
    var uploadedBatches: [[ScrobbleRecord]] = []
    var shouldFailUpload = false
    var statsResponse: ListeningStatsResponse?
    var recentItems: [RecentScrobbleItem] = []
    var trackStat: TrackListeningStat = TrackListeningStat(
        trackUri: "spotify:track:1",
        playCount: 3,
        totalListenedMs: 540_000,
        firstDiscoveredAt: Date(timeIntervalSince1970: 1_780_000_000),
        lastPlayedAt: Date(timeIntervalSince1970: 1_780_100_000)
    )

    func setFailUpload(_ fail: Bool) {
        shouldFailUpload = fail
    }

    func uploadBatch(_ items: [ScrobbleRecord]) async throws -> ScrobbleBatchUploadResponse {
        if shouldFailUpload {
            throw BackendError.transportError("Offline")
        }
        uploadedBatches.append(items)
        return ScrobbleBatchUploadResponse(accepted: items.count, inserted: items.count, duplicates: 0)
    }

    func fetchStats(period: ListeningStatsPeriod, tzOffsetMinutes: Int, limit: Int) async throws -> ListeningStatsResponse {
        if let statsResponse { return statsResponse }
        return ListeningStatsResponse(
            period: period.rawValue,
            rangeStart: Date(timeIntervalSince1970: 1_780_000_000),
            rangeEnd: Date(timeIntervalSince1970: 1_780_600_000),
            summary: ListeningStatsSummary(
                totalPlays: 12,
                totalListenedMs: 2_400_000,
                uniqueTracks: 6,
                uniqueArtists: 4,
                uniqueAlbums: 5,
                activeDays: 4,
                currentStreakDays: 3
            ),
            heatmap: [ListeningHeatmapDay(date: "2026-11-27", playCount: 4, listenedMs: 800_000)],
            topTracks: [],
            topArtists: [],
            topAlbums: []
        )
    }

    func fetchRecent(limit: Int) async throws -> [RecentScrobbleItem] {
        recentItems
    }

    func fetchTrackStats(trackURI: String) async throws -> TrackListeningStat {
        trackStat
    }

    func totalUploadedRecords() -> Int {
        uploadedBatches.reduce(0) { $0 + $1.count }
    }
}

private actor MockPlaylistServiceForSnapshot: PlaylistServicing {
    let pages: [Int: SpotifyPaging<SpotifyPlaylistItem>]

    init(pages: [Int: SpotifyPaging<SpotifyPlaylistItem>]) {
        self.pages = pages
    }

    func fetchCurrentUserPlaylists(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylist> {
        SpotifyPaging(items: [])
    }

    func fetchPlaylistItems(playlistID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistItem> {
        pages[offset] ?? SpotifyPaging(items: [])
    }

    func createPlaylist(name: String, description: String?, isPublic: Bool) async throws -> SpotifyPlaylist {
        SpotifyPlaylist(id: "new", uri: "spotify:playlist:new", name: name)
    }

    func addItems(playlistID: String, uris: [String], position: Int?) async throws -> String? { nil }
    func removeItems(playlistID: String, uris: [String], snapshotID: String?) async throws -> String? { nil }
}

private actor MockPlaylistSnapshotService: PlaylistSnapshotServicing {
    var lastUploadedItems: [PlaylistSnapshotTrackPayload] = []
    var snapshots: [PlaylistSnapshotSummary] = []

    func createSnapshot(
        spotifyPlaylistID: String,
        playlistName: String,
        playlistDescription: String?,
        artworkURL: String?,
        spotifySnapshotID: String?,
        note: String?,
        force: Bool,
        items: [PlaylistSnapshotTrackPayload]
    ) async throws -> PlaylistSnapshotCreateResponse {
        lastUploadedItems = items
        let hash = PlaylistSnapshotHasher.contentHash(for: items)
        if let latest = snapshots.first, latest.contentHash == hash, !force {
            return PlaylistSnapshotCreateResponse(created: false, deduplicated: true, snapshot: latest)
        }
        let summary = PlaylistSnapshotSummary(
            id: UUID().uuidString,
            spotifyPlaylistId: spotifyPlaylistID,
            playlistName: playlistName,
            playlistDescription: playlistDescription,
            artworkUrl: artworkURL,
            spotifySnapshotId: spotifySnapshotID,
            contentHash: hash,
            version: (snapshots.first?.version ?? 0) + 1,
            trackCount: items.count,
            note: note,
            createdAt: Date()
        )
        snapshots.insert(summary, at: 0)
        return PlaylistSnapshotCreateResponse(created: true, deduplicated: false, snapshot: summary)
    }

    func listOverviews() async throws -> [PlaylistSnapshotOverview] {
        guard let latest = snapshots.first else { return [] }
        return [
            PlaylistSnapshotOverview(
                spotifyPlaylistId: latest.spotifyPlaylistId,
                playlistName: latest.playlistName,
                artworkUrl: latest.artworkUrl,
                latestSnapshotId: latest.id,
                latestVersion: latest.version,
                snapshotCount: snapshots.count,
                latestTrackCount: latest.trackCount,
                latestContentHash: latest.contentHash,
                lastSnapshotAt: latest.createdAt
            )
        ]
    }

    func listSnapshots(spotifyPlaylistID: String) async throws -> [PlaylistSnapshotSummary] {
        snapshots
    }

    func fetchSnapshotDetail(spotifyPlaylistID: String, snapshotID: String) async throws -> PlaylistSnapshotDetail {
        let s = snapshots.first!
        return PlaylistSnapshotDetail(
            id: s.id,
            spotifyPlaylistId: s.spotifyPlaylistId,
            playlistName: s.playlistName,
            playlistDescription: s.playlistDescription,
            artworkUrl: s.artworkUrl,
            spotifySnapshotId: s.spotifySnapshotId,
            contentHash: s.contentHash,
            version: s.version,
            trackCount: s.trackCount,
            note: s.note,
            createdAt: s.createdAt,
            items: []
        )
    }

    func diffSnapshots(spotifyPlaylistID: String, fromSnapshotID: String, toSnapshotID: String) async throws -> PlaylistSnapshotDiff {
        let s = snapshots.first!
        return PlaylistSnapshotDiff(
            spotifyPlaylistId: spotifyPlaylistID,
            fromSnapshot: s,
            toSnapshot: s,
            summary: PlaylistSnapshotDiffSummary(
                fromTrackCount: 2,
                toTrackCount: 2,
                addedCount: 0,
                removedCount: 0,
                suspectedUnavailableCount: 0,
                unchangedCount: 2
            ),
            added: [],
            removed: [],
            suspectedUnavailable: []
        )
    }

    func exportSnapshot(spotifyPlaylistID: String, snapshotID: String, format: PlaylistSnapshotExportFormat) async throws -> String {
        format == .markdown ? "# Playlist Export" : "{}"
    }
}

@Suite("Phase 5B — ScrobbleReporter, Listening Archive & Playlist Snapshots")
struct Phase5BArchiveAndSnapshotsTests {
    @Test("ScrobbleReporter triggers at >= 30s or >= 50% duration, buffers offline, and flushes on reconnect")
    @MainActor
    func scrobbleReporterThresholdsAndOfflineRetry() async {
        let clock = TestClock()
        let queueStore = InMemoryScrobbleQueueStore()
        let service = MockScrobbleService()
        await service.setFailUpload(true)

        @MainActor
        final class SignInFlag {
            var isSignedIn = false
        }
        let flag = SignInFlag()
        let reporter = ScrobbleReporter(
            scrobbleService: service,
            queueStore: queueStore,
            cursorStore: InMemoryScrobbleCursorStore(),
            isUploadAllowed: { flag.isSignedIn },
            clock: clock
        )

        let normalTrack = SpotifyTrack(
            id: "track-1",
            uri: "spotify:track:track-1",
            name: "Midnight City",
            durationMs: 240_000,
            artists: [SpotifyArtist(id: "a1", name: "M83")]
        )
        let playingState = PlaybackState(
            device: PlaybackDevice(id: "d1", isActive: true, name: "MacBook Pro", type: "Computer"),
            progressMs: 0,
            isPlaying: true,
            item: normalTrack
        )

        // Start playback -> 0s listened
        reporter.observePlayback(state: playingState, interpolatedProgressMs: 0)
        #expect(reporter.pendingCount == 0)

        // Advance 20s -> still below 30s & below 50% (120s)
        clock.advance(by: .seconds(20))
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 20_000, isPlaying: true, item: normalTrack),
            interpolatedProgressMs: 20_000
        )
        #expect(reporter.pendingCount == 0)

        // Pause for 40s -> paused time must NOT count toward listening threshold
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 20_000, isPlaying: false, item: normalTrack),
            interpolatedProgressMs: 20_000
        )
        clock.advance(by: .seconds(40))
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 20_000, isPlaying: true, item: normalTrack),
            interpolatedProgressMs: 20_000
        )
        #expect(reporter.pendingCount == 0)

        // Play 12s more -> 32s total listened >= 30s threshold -> enqueued offline!
        clock.advance(by: .seconds(12))
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 32_000, isPlaying: true, item: normalTrack),
            interpolatedProgressMs: 32_000
        )
        #expect(reporter.pendingCount == 1)
        #expect(queueStore.loadPending().count == 1)
        #expect(queueStore.loadPending().first?.idempotencyKey.hasPrefix("spotify:track:track-1#") == true)

        // Short interlude track (20s duration): 10s listened >= 50% -> triggers immediately!
        let shortTrack = SpotifyTrack(
            id: "track-short",
            uri: "spotify:track:track-short",
            name: "Intro",
            durationMs: 20_000,
            artists: [SpotifyArtist(id: "a1", name: "M83")]
        )
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 0, isPlaying: true, item: shortTrack),
            interpolatedProgressMs: 0
        )
        clock.advance(by: .seconds(11))
        reporter.observePlayback(
            state: PlaybackState(device: playingState.device, progressMs: 11_000, isPlaying: true, item: shortTrack),
            interpolatedProgressMs: 11_000
        )
        #expect(reporter.pendingCount == 2)

        // Backend signs in while network fails -> queue stays preserved for retry
        flag.isSignedIn = true
        let failedFlush = await reporter.flushPending()
        #expect(failedFlush == 0)
        #expect(reporter.pendingCount == 2)

        // Network recovers -> batch flushes and clears offline queue
        await service.setFailUpload(false)
        let uploaded = await reporter.flushPending()
        #expect(uploaded == 2)
        #expect(reporter.pendingCount == 0)
        #expect(queueStore.loadPending().isEmpty)
        #expect(await service.totalUploadedRecords() == 2)
    }

    @Test("ScrobbleReporter updates full track duration, ignores stalled progress, and handles background suspension")
    @MainActor
    func scrobbleReporterFullDurationAndStalledProgressGuard() async {
        let clock = TestClock()
        let queueStore = InMemoryScrobbleQueueStore()
        let cursorStore = InMemoryScrobbleCursorStore()
        let service = MockScrobbleService()

        let reporter = ScrobbleReporter(
            scrobbleService: service,
            queueStore: queueStore,
            cursorStore: cursorStore,
            isUploadAllowed: { false }, // Keep in queue so we can inspect exact persisted records
            clock: clock
        )

        let device = PlaybackDevice(id: "d1", isActive: true, name: "MacBook Pro", type: "Computer")
        let trackA = SpotifyTrack(
            id: "full-track",
            uri: "spotify:track:full-track",
            name: "Full Song",
            durationMs: 240_000,
            artists: [SpotifyArtist(id: "a1", name: "Artist A")]
        )
        let trackB = SpotifyTrack(
            id: "stalled-track",
            uri: "spotify:track:stalled-track",
            name: "Paused Externally",
            durationMs: 200_000,
            artists: [SpotifyArtist(id: "a2", name: "Artist B")]
        )

        // Start Track A and listen continuously for 180s in 15s polling steps
        reporter.observePlayback(
            state: PlaybackState(device: device, progressMs: 0, isPlaying: true, item: trackA),
            interpolatedProgressMs: 0
        )
        for step in 1 ... 12 {
            clock.advance(by: .seconds(15))
            let pos = step * 15_000
            reporter.observePlayback(
                state: PlaybackState(device: device, progressMs: pos, isPlaying: true, item: trackA),
                interpolatedProgressMs: pos
            )
        }

        // Background suspension at 190s -> finalizes up to 190s and persists to disk
        clock.advance(by: .seconds(10))
        reporter.handlePlaybackSuspended(interpolatedProgressMs: 190_000)
        #expect(queueStore.loadPending().count == 1)
        #expect(queueStore.loadPending().first?.listenedMs == 190_000)

        // Resume from background 40s later while same track continued playing to 230s
        clock.advance(by: .seconds(40))
        reporter.observePlayback(
            state: PlaybackState(device: device, progressMs: 230_000, isPlaying: true, item: trackA),
            interpolatedProgressMs: 230_000
        )

        // Switch to Track B at 240s -> Track A should have full ~240s duration under the SAME idempotencyKey!
        clock.advance(by: .seconds(10))
        reporter.observePlayback(
            state: PlaybackState(device: device, progressMs: 0, isPlaying: true, item: trackB),
            interpolatedProgressMs: 0
        )
        #expect(queueStore.loadPending().count == 1)
        #expect(queueStore.loadPending().first?.trackUri == "spotify:track:full-track")
        #expect(queueStore.loadPending().first?.listenedMs == 240_000)

        // Track B plays 5s, then pauses externally on Spotify (progress stays at 5_000 while wall clock advances 45s)
        clock.advance(by: .seconds(5))
        reporter.observePlayback(
            state: PlaybackState(device: device, progressMs: 5_000, isPlaying: true, item: trackB),
            interpolatedProgressMs: 5_000
        )
        clock.advance(by: .seconds(45))
        reporter.observePlayback(
            state: PlaybackState(device: device, progressMs: 5_000, isPlaying: false, item: trackB),
            interpolatedProgressMs: 5_000
        )
        // Must NOT falsely enqueue Track B since progress never moved past 5s!
        #expect(queueStore.loadPending().count == 1)
    }

    @Test("ScrobbleReporter ingests Spotify recently-played history incrementally and PlayerStore handles 403 scope gracefully")
    @MainActor
    func recentlyPlayedBackfillAndScopeFallback() async {
        let clock = TestClock()
        let queueStore = InMemoryScrobbleQueueStore()
        let cursorStore = InMemoryScrobbleCursorStore()
        let scrobbleService = MockScrobbleService()

        let reporter = ScrobbleReporter(
            scrobbleService: scrobbleService,
            queueStore: queueStore,
            cursorStore: cursorStore,
            isUploadAllowed: { false },
            clock: clock
        )

        let playerService = MockPlayerService()
        let playerStore = PlayerStore(
            playerService: playerService,
            libraryService: MockLibraryService(),
            clock: clock,
            scrobbleReporter: reporter
        )

        // 1. Missing scope returns 403 -> marks needsRecentlyPlayedScope without polluting playback error banner
        await playerService.setRecentlyPlayed(.failure(SpotifyError.forbidden(message: "Insufficient client scope")))
        let countOn403 = await playerStore.syncRecentlyPlayedHistory(force: true)
        #expect(countOn403 == 0)
        #expect(reporter.needsRecentlyPlayedScope == true)
        #expect(playerStore.lastErrorMessage == nil)

        // 2. After re-auth, recently-played returns 2 background tracks
        clock.advance(by: .seconds(20))
        let historyTrack1 = SpotifyTrack(
            id: "bg-1",
            uri: "spotify:track:bg-1",
            name: "Background Song 1",
            durationMs: 210_000,
            artists: [SpotifyArtist(id: "ar1", name: "Artist One")]
        )
        let historyTrack2 = SpotifyTrack(
            id: "bg-2",
            uri: "spotify:track:bg-2",
            name: "Background Song 2",
            durationMs: 180_000,
            artists: [SpotifyArtist(id: "ar2", name: "Artist Two")]
        )
        let response = SpotifyRecentlyPlayedResponse(
            items: [
                SpotifyPlayHistoryItem(track: historyTrack2, playedAt: "2026-11-27T10:10:00.250Z"),
                SpotifyPlayHistoryItem(track: historyTrack1, playedAt: "2026-11-27T10:05:00Z")
            ],
            cursors: SpotifyRecentlyPlayedCursors(after: "1795774200250", before: "1795773900000")
        )
        await playerService.setRecentlyPlayed(.success(response))

        let backfilled = await playerStore.syncRecentlyPlayedHistory(force: true)
        #expect(backfilled == 2)
        #expect(reporter.needsRecentlyPlayedScope == false)
        #expect(reporter.pendingCount == 2)
        #expect(cursorStore.loadLastRecentlyPlayedAfterMs() == 1_795_774_200_250)

        let queued = queueStore.loadPending()
        #expect(queued.map(\.trackUri) == ["spotify:track:bg-1", "spotify:track:bg-2"])
        #expect(queued.map(\.listenedMs) == [210_000, 180_000])

        // 3. Re-syncing the same payload skips already-ingested timestamps via cursor
        clock.advance(by: .seconds(20))
        let duplicateBackfill = await playerStore.syncRecentlyPlayedHistory(force: true)
        #expect(duplicateBackfill == 0)
        #expect(reporter.pendingCount == 2)
        let calls = await playerService.fetchRecentlyPlayedCalls
        #expect(calls.last?.afterMs == 1_795_774_200_250)
    }

    @Test("PlaylistSnapshotHasher produces deterministic SHA-256 hash sensitive to order and availability")
    func snapshotHasherDeterminism() {
        let trackA = PlaylistSnapshotTrackPayload(
            trackUri: "spotify:track:a",
            trackName: "Song A",
            artistName: "Artist A",
            isAvailable: true
        )
        let trackB = PlaylistSnapshotTrackPayload(
            trackUri: "spotify:track:b",
            trackName: "Song B",
            artistName: "Artist B",
            isAvailable: true
        )
        let trackBUnavailable = PlaylistSnapshotTrackPayload(
            trackUri: "spotify:track:b",
            trackName: "Song B",
            artistName: "Artist B",
            isAvailable: false
        )

        let hashAB = PlaylistSnapshotHasher.contentHash(for: [trackA, trackB])
        let hashABAgain = PlaylistSnapshotHasher.contentHash(for: [trackA, trackB])
        let hashBA = PlaylistSnapshotHasher.contentHash(for: [trackB, trackA])
        let hashUnavailable = PlaylistSnapshotHasher.contentHash(for: [trackA, trackBUnavailable])

        #expect(hashAB.count == 64)
        #expect(hashAB == hashABAgain)
        #expect(hashAB != hashBA)
        #expect(hashAB != hashUnavailable)
    }

    @Test("PlaylistSnapshotStore paginates full playlist tracks, deduplicates unchanged snapshots, and exports")
    @MainActor
    func playlistSnapshotStorePaginationAndDeduplication() async {
        let t1 = SpotifyPlaylistItem(
            item: SpotifyTrack(id: "1", uri: "spotify:track:1", name: "Track 1", durationMs: 180_000, artists: [SpotifyArtist(name: "A1")])
        )
        let t2 = SpotifyPlaylistItem(
            item: SpotifyTrack(id: "2", uri: "spotify:track:2", name: "Track 2", durationMs: 200_000, artists: [SpotifyArtist(name: "A2")])
        )

        let playlistService = MockPlaylistServiceForSnapshot(pages: [
            0: SpotifyPaging(items: [t1], limit: 1, next: "https://api.spotify.com/next", offset: 0, total: 2),
            1: SpotifyPaging(items: [t2], limit: 1, next: nil, offset: 1, total: 2)
        ])
        let snapshotService = MockPlaylistSnapshotService()

        let store = PlaylistSnapshotStore(
            snapshotService: snapshotService,
            playlistService: playlistService,
            libraryService: MockLibraryService(),
            isBackendSignedIn: { true }
        )

        let playlist = SpotifyPlaylist(id: "pl-1", uri: "spotify:playlist:pl-1", name: "My Mix")
        let first = await store.createSnapshot(for: playlist)
        #expect(first?.created == true)
        #expect(first?.snapshot.version == 1)
        #expect(await snapshotService.lastUploadedItems.count == 2)
        #expect(store.overviews.count == 1)

        // Second upload with identical playlist content deduplicates cleanly
        let second = await store.createSnapshot(for: playlist)
        #expect(second?.created == false)
        #expect(second?.deduplicated == true)

        let markdown = await store.exportSnapshot(
            spotifyPlaylistID: playlist.id,
            snapshotID: first!.snapshot.id,
            format: .markdown
        )
        #expect(markdown == "# Playlist Export")
    }

    @Test("Liked Songs snapshots include every page and preserve library timestamps")
    @MainActor
    func likedSongsSnapshotPagination() async throws {
        let firstTrack = SpotifySavedTrack(
            addedAt: "2026-11-27T00:00:00Z",
            track: SpotifyTrack(id: "a", uri: "spotify:track:a", name: "Track A")
        )
        let secondTrack = SpotifySavedTrack(
            addedAt: "2026-11-26T00:00:00.100Z",
            track: SpotifyTrack(id: "b", uri: "spotify:track:b", name: "Track B")
        )
        let libraryService = MockLibraryService(savedTracksPages: [
            0: .success(SpotifyPaging(items: [firstTrack], total: 2)),
            1: .success(SpotifyPaging(items: [secondTrack], total: 2))
        ])
        let snapshotService = MockPlaylistSnapshotService()
        let store = PlaylistSnapshotStore(
            snapshotService: snapshotService,
            playlistService: MockPlaylistServiceForSnapshot(pages: [:]),
            libraryService: libraryService,
            isBackendSignedIn: { true }
        )

        let snapshotID = PlaylistSnapshotStore.likedSongsSnapshotID(for: "listener-a")
        #expect(snapshotID != PlaylistSnapshotStore.likedSongsSnapshotID(for: "listener-b"))
        let creation = await store.createLikedSongsSnapshot(for: "listener-a", note: "Backup")
        let result = try #require(creation)
        #expect(result.snapshot.spotifyPlaylistId == snapshotID)
        #expect(result.snapshot.playlistName == "我点赞的歌曲")
        #expect(result.snapshot.note == "Backup")
        #expect(store.snapshots(for: snapshotID) == [result.snapshot])
        #expect(store.overviews.first?.spotifyPlaylistId == snapshotID)

        let items = await snapshotService.lastUploadedItems
        #expect(items.map(\.trackUri) == ["spotify:track:a", "spotify:track:b"])
        #expect(items.map { $0.addedAt != nil } == [true, true])

        let repeatBackup = await store.createLikedSongsSnapshot(for: "listener-a")
        #expect(repeatBackup?.deduplicated == true)
        #expect(store.snapshots(for: snapshotID).count == 1)
    }

    @Test("Liked Songs snapshots never upload a partial library", arguments: [2, 10_001])
    @MainActor
    func incompleteLikedSongsSnapshot(total: Int) async {
        let track = SpotifySavedTrack(track: SpotifyTrack(id: "a", uri: "spotify:track:a", name: "Track A"))
        let libraryService = MockLibraryService(savedTracksPages: [
            0: .success(SpotifyPaging(items: [track], total: total)),
            1: .failure(.rateLimited(retryAfterSeconds: 10, reason: "QUOTA_EXCEEDED"))
        ])
        let snapshotService = MockPlaylistSnapshotService()
        let store = PlaylistSnapshotStore(
            snapshotService: snapshotService,
            playlistService: MockPlaylistServiceForSnapshot(pages: [:]),
            libraryService: libraryService,
            isBackendSignedIn: { true }
        )

        let result = await store.createLikedSongsSnapshot(for: "listener")
        #expect(result == nil)
        #expect(store.errorMessage != nil)
        #expect(await snapshotService.snapshots.isEmpty)
    }
}
