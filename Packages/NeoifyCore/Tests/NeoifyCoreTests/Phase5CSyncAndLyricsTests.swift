import Foundation
import Testing
@testable import NeoifyCore

private actor MockDirectLyricsService: LyricsServicing {
    var fetchCount = 0

    func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics? {
        fetchCount += 1
        return TrackLyrics(
            trackName: track.name,
            artistName: track.artistNames,
            syncedLines: [LyricLine(id: 0, timeMs: 10_000, text: "Direct LRCLIB line")],
            source: "lrclib"
        )
    }
}

private actor MockSyncService: SyncServicing {
    var state = CloudSyncState(version: 0)
    var notes: [String: TrackNoteItem] = [:]
    var simulateConflictOnce = false

    func triggerConflictOnce() {
        simulateConflictOnce = true
    }

    func pullState(sinceVersion: Int?, since: Date?) async throws -> SyncPullResponse {
        SyncPullResponse(
            notModified: sinceVersion == state.version && notes.isEmpty,
            state: state,
            trackNotes: Array(notes.values)
        )
    }

    func updateState(
        baseVersion: Int?,
        preferences: SyncPreferencesPayload?,
        deviceAliases: [String: String]?,
        playlistGroups: [PlaylistGroupItem]?,
        pinnedPlaylistIds: [String]?
    ) async throws -> CloudSyncState {
        if simulateConflictOnce {
            simulateConflictOnce = false
            state = CloudSyncState(
                version: state.version + 1,
                preferences: state.preferences,
                deviceAliases: state.deviceAliases,
                playlistGroups: state.playlistGroups,
                pinnedPlaylistIds: state.pinnedPlaylistIds
            )
            throw BackendError.serverError(statusCode: 409, code: "SYNC_VERSION_CONFLICT", message: "Conflict")
        }

        state = CloudSyncState(
            version: state.version + 1,
            preferences: preferences ?? state.preferences,
            deviceAliases: deviceAliases ?? state.deviceAliases,
            playlistGroups: playlistGroups ?? state.playlistGroups,
            pinnedPlaylistIds: pinnedPlaylistIds ?? state.pinnedPlaylistIds
        )
        return state
    }

    func listNotes(trackURI: String?) async throws -> [TrackNoteItem] {
        if let trackURI {
            return notes[trackURI].map { [$0] } ?? []
        }
        return Array(notes.values)
    }

    func upsertNote(
        trackURI: String,
        trackName: String?,
        artistName: String?,
        note: String,
        bookmarks: [TrackBookmarkItem]
    ) async throws -> TrackNoteItem {
        let item = TrackNoteItem(
            trackUri: trackURI,
            trackName: trackName,
            artistName: artistName,
            note: note,
            bookmarks: bookmarks,
            version: (notes[trackURI]?.version ?? 0) + 1
        )
        notes[trackURI] = item
        return item
    }

    func deleteNote(trackURI: String) async throws {
        notes.removeValue(forKey: trackURI)
    }
}

@Suite("Phase 5C — Cloud Sync & Enhanced Lyrics Center")
struct Phase5CSyncAndLyricsTests {
    @Test("TrackLyrics applies offsetMs calibration and matches bilingual translation lines within ±800ms")
    func lyricsOffsetAndBilingualMatching() {
        let lines = [
            LyricLine(id: 0, timeMs: 10_000, text: "Waiting in a car"),
            LyricLine(id: 1, timeMs: 20_000, text: "Waiting for a ride")
        ]
        let bilingual = [
            LyricLine(id: 0, timeMs: 10_200, text: "在车里静静等候"),
            LyricLine(id: 1, timeMs: 20_100, text: "等待启程")
        ]

        let lyrics = TrackLyrics(
            trackName: "Midnight City",
            artistName: "M83",
            syncedLines: lines,
            offsetMs: 1_000,
            bilingualLines: bilingual
        )

        // At 9.5s playback + 1.0s offset = 10.5s -> line 0 is active
        #expect(lyrics.activeLineIndex(at: 9_500) == 0)
        // With -1.0s offset, at 10.5s playback - 1.0s = 9.5s -> still before line 0
        #expect(lyrics.withOffsetMs(-1_000).activeLineIndex(at: 10_500) == nil)
        #expect(lyrics.translation(for: lines[0]) == "在车里静静等候")
        #expect(lyrics.translation(for: lines[1]) == "等待启程")
    }

    @Test("BackendEnhancedLyricsService uses backend when signed in and falls back to direct LRCLIB when offline")
    func enhancedLyricsFallback() async throws {
        let keychain = InMemoryKeychainStore()
        try keychain.writeCodable(
            BackendAuthTokens(
                accessToken: "valid-token",
                refreshToken: "refresh-token",
                expiresAt: Date().addingTimeInterval(3600)
            ),
            for: .backendTokens
        )
        let config = BackendConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "https://api.neoify.test" }
        )

        let mockHTTP = MockHTTPClient { request, _ in
            if request.url.path == "/v1/lyrics" {
                let body = """
                {
                  "found": true,
                  "trackUri": "spotify:track:m83",
                  "trackName": "Midnight City",
                  "artistName": "M83",
                  "instrumental": false,
                  "syncedLyrics": "[00:10.00]Backend synced line",
                  "bilingualLyrics": "[00:10.00]后端双语歌词",
                  "offsetMs": -300,
                  "source": "lrclib",
                  "hasUserOverride": true,
                  "cacheHit": true
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            }
            return HTTPResponse(statusCode: 500)
        }

        let authManager = BackendAuthManager(httpClient: mockHTTP, keychain: keychain, configuration: config)
        let apiClient = BackendAPIClient(httpClient: mockHTTP, authManager: authManager)
        let directFallback = MockDirectLyricsService()

        let track = SpotifyTrack(id: "m83", uri: "spotify:track:m83", name: "Midnight City", durationMs: 243_000)

        // When signed in -> hits backend
        let signedInService = BackendEnhancedLyricsService(
            apiClient: apiClient,
            fallbackDirectService: directFallback,
            isBackendAvailable: { true }
        )
        let backendResult = try await signedInService.fetchLyrics(for: track)
        #expect(backendResult?.offsetMs == -300)
        #expect(backendResult?.syncedLines.first?.text == "Backend synced line")
        #expect(backendResult?.bilingualLines.first?.text == "后端双语歌词")
        #expect(await directFallback.fetchCount == 0)

        // When signed out -> seamlessly falls back to direct LRCLIB
        let signedOutService = BackendEnhancedLyricsService(
            apiClient: apiClient,
            fallbackDirectService: directFallback,
            isBackendAvailable: { false }
        )
        let directResult = try await signedOutService.fetchLyrics(for: track)
        #expect(directResult?.syncedLines.first?.text == "Direct LRCLIB line")
        #expect(await directFallback.fetchCount == 1)
    }

    @Test("CloudSyncStore syncs device aliases, pins, track notes and auto-recovers from 409 version conflict")
    @MainActor
    func cloudSyncStoreConflictRetryAndNotes() async {
        let syncService = MockSyncService()
        let store = CloudSyncStore(syncService: syncService, isBackendSignedIn: { true })

        await syncService.triggerConflictOnce()
        let aliasSaved = await store.setDeviceAlias(deviceKey: "dev-homepod", alias: "客厅音箱")
        #expect(aliasSaved == true)
        #expect(store.syncState.version == 2)
        #expect(store.syncState.deviceAliases["dev-homepod"] == "客厅音箱")

        let device = PlaybackDevice(id: "dev-homepod", isActive: true, name: "HomePod", type: "Speaker")
        #expect(store.displayName(for: device) == "客厅音箱")

        let pinned = await store.togglePinPlaylist("pl-1")
        #expect(pinned == true)
        #expect(store.isPlaylistPinned("pl-1") == true)

        let track = SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Test", artists: [SpotifyArtist(name: "Artist")])
        let bookmark = TrackBookmarkItem(positionMs: 42_000, label: "副歌进入")
        let savedNote = await store.upsertTrackNote(track: track, note: "很适合夜跑", bookmarks: [bookmark])
        #expect(savedNote?.note == "很适合夜跑")
        #expect(store.note(for: track.uri)?.bookmarks.first?.positionMs == 42_000)
    }
}
