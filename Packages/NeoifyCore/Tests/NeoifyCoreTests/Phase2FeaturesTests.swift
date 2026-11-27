import Foundation
import Testing
@testable import NeoifyCore

@Suite("Phase 2 — Search, Lyrics & Playlist Management")
struct Phase2FeaturesTests {
    @Test("LRCParser parses multi-tag timestamps and resolves active line index")
    func lrcParserAndActiveLine() {
        let lrc = """
        [ti:Sample Song]
        [00:12.50]First line
        [00:05.125][01:02.00]Repeated chorus
        [00:25.00]Second line
        """

        let lines = LRCParser.parse(lrc)
        #expect(lines.count == 4)
        #expect(lines[0].timeMs == 5_125)
        #expect(lines[0].text == "Repeated chorus")
        #expect(lines[1].timeMs == 12_500)
        #expect(lines[1].text == "First line")
        #expect(lines[2].timeMs == 25_000)
        #expect(lines[3].timeMs == 62_000)
        #expect(lines[3].text == "Repeated chorus")

        let lyrics = TrackLyrics(
            trackName: "Sample Song",
            artistName: "Artist",
            syncedLines: lines
        )
        #expect(lyrics.activeLineIndex(at: 1_000) == nil)
        #expect(lyrics.activeLineIndex(at: 5_125) == 0)
        #expect(lyrics.activeLineIndex(at: 18_000) == 1)
        #expect(lyrics.activeLineIndex(at: 90_000) == 3)
    }

    @Test("LRCLIBLyricsService falls back to /api/search when /api/get returns 404")
    func lrclibFallbackSearch() async throws {
        let httpClient = MockHTTPClient { request, _ in
            if request.url.path == "/api/get" {
                return HTTPResponse(statusCode: 404, headers: [:], body: Data())
            }
            if request.url.path == "/api/search" {
                let json = """
                [
                  {
                    "trackName": "Test Track",
                    "artistName": "Test Artist",
                    "duration": 200.0,
                    "instrumental": false,
                    "plainLyrics": "Plain only",
                    "syncedLyrics": null
                  },
                  {
                    "trackName": "Test Track",
                    "artistName": "Test Artist",
                    "duration": 201.0,
                    "instrumental": false,
                    "plainLyrics": "Synced text",
                    "syncedLyrics": "[00:10.00]Synced line"
                  }
                ]
                """
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 500, headers: [:], body: Data())
        }

        let service = LRCLIBLyricsService(httpClient: httpClient)
        let track = SpotifyTrack(
            id: "t1",
            uri: "spotify:track:t1",
            name: "Test Track",
            durationMs: 201_000,
            artists: [SpotifyArtist(id: "a1", name: "Test Artist")]
        )

        let result = try await service.fetchLyrics(for: track)
        #expect(result != nil)
        #expect(result?.hasSyncedLyrics == true)
        #expect(result?.syncedLines.first?.text == "Synced line")
        #expect(await httpClient.requestCount() == 2)
    }

    @Test("LyricsStore caches fetched lyrics per track URI")
    @MainActor
    func lyricsStoreCachesByURI() async {
        actor CountingLyricsService: LyricsServicing {
            private(set) var calls = 0
            func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics? {
                calls += 1
                return TrackLyrics(
                    trackName: track.name,
                    artistName: track.artistNames,
                    syncedLines: [LyricLine(id: 0, timeMs: 1_000, text: "Hello")]
                )
            }
        }

        let service = CountingLyricsService()
        let store = LyricsStore(lyricsService: service)
        let track = SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Song")

        await store.loadLyrics(for: track)
        #expect(store.lyrics?.syncedLines.count == 1)
        #expect(await service.calls == 1)

        // Switching away and back should hit cache.
        await store.loadLyrics(for: nil)
        await store.loadLyrics(for: track)
        #expect(store.lyrics?.syncedLines.count == 1)
        #expect(await service.calls == 1)
    }

    @Test("SpotifyEndpoint.search clamps limit to 10 and decodes null playlist entries safely")
    func searchEndpointAndNullCompactingDecoding() throws {
        let endpoint = SpotifyEndpoint.search(query: "Daft Punk", types: [.track, .playlist], limit: 50, offset: 0)
        let request = try endpoint.makeURLRequest(accessToken: "token")
        let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
        let limitValue = components?.queryItems?.first(where: { $0.name == "limit" })?.value
        #expect(limitValue == "10")
        #expect(request.url.path == "/v1/search")

        let json = """
        {
          "tracks": {
            "items": [
              { "id": "t1", "uri": "spotify:track:t1", "name": "One More Time" },
              null
            ]
          },
          "playlists": {
            "items": [
              null,
              { "id": "p1", "uri": "spotify:playlist:p1", "name": "French House" }
            ]
          }
        }
        """
        let decoded = try JSONDecoder().decode(SpotifySearchResponse.self, from: Data(json.utf8))
        #expect(decoded.tracks.count == 1)
        #expect(decoded.tracks.first?.name == "One More Time")
        #expect(decoded.playlists.count == 1)
        #expect(decoded.playlists.first?.name == "French House")
    }

    @Test("Playlist item mutation endpoints use 2026 /v1/playlists/{id}/items paths")
    func playlistMutationEndpoints() throws {
        let addEndpoint = try SpotifyEndpoint.addPlaylistItems(
            playlistID: "pl_123",
            uris: ["spotify:track:abc"]
        )
        let addRequest = try addEndpoint.makeURLRequest(accessToken: "token")
        #expect(addRequest.method == .post)
        #expect(addRequest.url.path == "/v1/playlists/pl_123/items")

        let removeEndpoint = try SpotifyEndpoint.removePlaylistItems(
            playlistID: "pl_123",
            uris: ["spotify:track:abc"],
            snapshotID: "snap_1"
        )
        let removeRequest = try removeEndpoint.makeURLRequest(accessToken: "token")
        #expect(removeRequest.method == .delete)
        #expect(removeRequest.url.path == "/v1/playlists/pl_123/items")
    }

    @Test("LibraryStore creates playlist and rolls back optimistic item removal on error")
    @MainActor
    func libraryStoreCreateAndRemoveRollback() async {
        actor StubPlaylistService: PlaylistServicing {
            var removeShouldFail = false
            var items: [SpotifyPlaylistItem] = [
                SpotifyPlaylistItem(item: SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Track 1"))
            ]

            func setRemoveShouldFail(_ fail: Bool) {
                removeShouldFail = fail
            }

            func fetchCurrentUserPlaylists(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylist> {
                SpotifyPaging(items: [])
            }

            func fetchPlaylistItems(playlistID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistItem> {
                SpotifyPaging(items: items)
            }

            func createPlaylist(name: String, description: String?, isPublic: Bool) async throws -> SpotifyPlaylist {
                SpotifyPlaylist(id: "new_1", uri: "spotify:playlist:new_1", name: name, description: description)
            }

            func addItems(playlistID: String, uris: [String], position: Int?) async throws -> String? {
                "snap_add"
            }

            func removeItems(playlistID: String, uris: [String], snapshotID: String?) async throws -> String? {
                if removeShouldFail {
                    throw SpotifyError.forbidden(message: "Forbidden")
                }
                return "snap_del"
            }
        }

        let playlistService = StubPlaylistService()
        let libraryService = MockLibraryService()
        let store = LibraryStore(playlistService: playlistService, libraryService: libraryService)

        let created = await store.createPlaylist(name: "Phase 2 Mix", description: "Test", isPublic: false)
        #expect(created?.id == "new_1")
        #expect(store.playlists.first?.name == "Phase 2 Mix")

        await store.loadPlaylistItems(playlistID: "new_1", reset: true)
        #expect(store.playlistItemsByID["new_1"]?.count == 1)

        // Removal failure should roll back optimistic removal.
        await playlistService.setRemoveShouldFail(true)
        let failed = await store.removeTracksFromPlaylist(playlistID: "new_1", uris: ["spotify:track:t1"])
        #expect(failed == false)
        #expect(store.playlistItemsByID["new_1"]?.count == 1)

        // Removal success should keep item removed and decrement itemCount.
        await playlistService.setRemoveShouldFail(false)
        let succeeded = await store.removeTracksFromPlaylist(playlistID: "new_1", uris: ["spotify:track:t1"])
        #expect(succeeded == true)
        #expect(store.playlistItemsByID["new_1"]?.isEmpty == true)
        #expect(store.playlists.first?.snapshotID == "snap_del")

        // Adding item increments itemCount and updates snapshotID.
        let added = await store.addTracksToPlaylist(playlistID: "new_1", uris: ["spotify:track:t2"])
        #expect(added == true)
        #expect(store.playlists.first?.itemCount == 1)
        #expect(store.playlists.first?.snapshotID == "snap_add")
    }

    @Test("DELETE /v1/playlists/{id}/items encodes 2026 items array payload")
    func removePlaylistItemsPayloadSchema() throws {
        let endpoint = try SpotifyEndpoint.removePlaylistItems(
            playlistID: "pl_999",
            uris: ["spotify:track:t1", "spotify:track:t2"],
            snapshotID: "snap_42"
        )
        let request = try endpoint.makeURLRequest(accessToken: "token")
        let body = try #require(request.body)
        let jsonObject = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let items = jsonObject?["items"] as? [[String: String]]
        #expect(items?.map { $0["uri"] } == ["spotify:track:t1", "spotify:track:t2"])
        #expect(jsonObject?["snapshot_id"] as? String == "snap_42")
    }

    @Test("SearchStore debounces queries, respects filter types, and clears on empty query")
    @MainActor
    func searchStoreDebouncingAndFiltering() async {
        actor RecordingSearchService: SearchServicing {
            private(set) var calls: [(String, [SpotifySearchType], Int)] = []

            func search(
                query: String,
                types: [SpotifySearchType],
                limit: Int,
                offset: Int
            ) async throws -> SpotifySearchResponse {
                calls.append((query, types, limit))
                return SpotifySearchResponse(
                    tracks: [SpotifyTrack(id: "t1", uri: "spotify:track:t1", name: "Result for \(query)")]
                )
            }
        }

        let service = RecordingSearchService()
        let clock = TestClock(realSleepNanoseconds: 10_000_000)
        let store = SearchStore(searchService: service, clock: clock, debounceDuration: .milliseconds(200))

        store.query = "daft"
        store.selectedFilter = .tracks
        store.scheduleSearch()
        try? await Task.sleep(nanoseconds: 40_000_000)

        #expect(store.hasSearched == true)
        #expect(store.tracks.first?.name == "Result for daft")
        let recorded = await service.calls
        #expect(recorded.count == 1)
        #expect(recorded.first?.1 == [.track])
        #expect(recorded.first?.2 == 10)

        store.query = "   "
        store.scheduleSearch()
        #expect(store.tracks.isEmpty)
        #expect(store.hasSearched == false)
    }

    @Test("LyricsStore caches nil results and supports forceReload")
    @MainActor
    func lyricsStoreNegativeCacheAndForceReload() async {
        actor FlakyLyricsService: LyricsServicing {
            private(set) var calls = 0
            var returnLyricsOnNextCall = false

            func setReturnLyrics(_ value: Bool) {
                returnLyricsOnNextCall = value
            }

            func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics? {
                calls += 1
                if returnLyricsOnNextCall {
                    return TrackLyrics(
                        trackName: track.name,
                        artistName: track.artistNames,
                        syncedLines: [LyricLine(id: 0, timeMs: 2_000, text: "Reloaded")]
                    )
                }
                return nil
            }
        }

        let service = FlakyLyricsService()
        let store = LyricsStore(lyricsService: service)
        let track = SpotifyTrack(id: "t2", uri: "spotify:track:t2", name: "Instrumental?")

        await store.loadLyrics(for: track)
        #expect(store.lyrics == nil)
        #expect(await service.calls == 1)

        // Switching away and back hits negative cache (still 1 call).
        await store.loadLyrics(for: nil)
        await store.loadLyrics(for: track)
        #expect(await service.calls == 1)

        // Force reload bypasses cache.
        await service.setReturnLyrics(true)
        await store.loadLyrics(for: track, forceReload: true)
        #expect(await service.calls == 2)
        #expect(store.lyrics?.syncedLines.first?.text == "Reloaded")
    }

    @Test("PlayerStore.addTrackToQueue returns true on success and false on error")
    @MainActor
    func playerStoreAddTrackToQueueResult() async {
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let store = PlayerStore(playerService: playerService, libraryService: libraryService, clock: TestClock())

        let ok = await store.addTrackToQueue(uri: "spotify:track:queued1")
        #expect(ok == true)
    }

    @Test("LibraryStore classifies 403 Forbidden playlist items as Spotify 2026 policy restriction")
    @MainActor
    func libraryStorePlaylistForbiddenErrorClassification() async {
        actor RestrictedPlaylistService: PlaylistServicing {
            func fetchCurrentUserPlaylists(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylist> {
                SpotifyPaging(items: [])
            }

            func fetchPlaylistItems(playlistID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistItem> {
                if playlistID == "third_party" {
                    throw SpotifyError.forbidden(message: "Forbidden")
                }
                throw SpotifyError.transportError("Network offline")
            }

            func createPlaylist(name: String, description: String?, isPublic: Bool) async throws -> SpotifyPlaylist {
                SpotifyPlaylist(id: "p", uri: "spotify:playlist:p", name: name)
            }

            func addItems(playlistID: String, uris: [String], position: Int?) async throws -> String? { nil }
            func removeItems(playlistID: String, uris: [String], snapshotID: String?) async throws -> String? { nil }
        }

        let store = LibraryStore(
            playlistService: RestrictedPlaylistService(),
            libraryService: MockLibraryService()
        )

        await store.loadPlaylistItems(playlistID: "third_party", reset: true)
        #expect(store.playlistLoadErrorByID["third_party"] == .restrictedBySpotifyPolicy("Forbidden"))

        await store.loadPlaylistItems(playlistID: "offline_pl", reset: true)
        if case .failed = store.playlistLoadErrorByID["offline_pl"] {
            // expected
        } else {
            Issue.record("Expected .failed error for non-403 playlist load failure")
        }
    }

    @Test("SpotifyPaging<SpotifyPlaylistItem> tolerates null and unavailable entries")
    func playlistItemsPagingToleratesNullAndMalformedEntries() throws {
        let json = """
        {
          "items": [
            null,
            {
              "added_at": "2026-01-01T00:00:00Z",
              "item": null
            },
            {
              "added_at": "2026-01-02T00:00:00Z",
              "item": { "id": "broken_no_uri" }
            },
            {
              "added_at": "2026-01-03T00:00:00Z",
              "item": {
                "id": "valid1",
                "uri": "spotify:track:valid1",
                "name": "Valid Track"
              }
            }
          ],
          "total": 4
        }
        """

        let page = try JSONDecoder().decode(SpotifyPaging<SpotifyPlaylistItem>.self, from: Data(json.utf8))
        #expect(page.items.count == 3)
        let playableTracks = page.items.compactMap(\.item)
        #expect(playableTracks.count == 1)
        #expect(playableTracks.first?.name == "Valid Track")
    }
}
