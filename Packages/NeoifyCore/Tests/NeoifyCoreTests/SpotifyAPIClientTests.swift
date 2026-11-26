import Foundation
import Testing
@testable import NeoifyCore

@Suite("2026 Spotify API Client & Decoding")
struct SpotifyAPIClientTests {
    private func makeClient(
        fixedNow: Date = Date(timeIntervalSince1970: 1_780_000_000),
        handler: @escaping MockHTTPClient.Handler
    ) throws -> (SpotifyAPIClient, MockHTTPClient, InMemoryKeychainStore) {
        let keychain = InMemoryKeychainStore()
        try keychain.writeCodable(
            AuthTokens(
                accessToken: "valid_token",
                refreshToken: "refresh_1",
                expiresAt: fixedNow.addingTimeInterval(3600)
            ),
            for: .authTokens
        )
        let http = MockHTTPClient(handler: handler)
        let config = ClientIDConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "clientid1234567890abcdef12345678" }
        )
        let auth = AuthManager(
            httpClient: http,
            keychain: keychain,
            clientIDConfig: config,
            nowProvider: { fixedNow }
        )
        return (SpotifyAPIClient(httpClient: http, authManager: auth), http, keychain)
    }

    @Test("2026 Playlist and Library services hit standard non-deprecated paths")
    func endpointsUse2026StandardPaths() async throws {
        let (apiClient, http, _) = try makeClient { request, _ in
            switch request.url.path {
            case "/v1/me/playlists":
                let body = """
                {
                  "items": [
                    {
                      "id": "pl_1",
                      "uri": "spotify:playlist:pl_1",
                      "name": "Late Night Coding",
                      "items": { "href": "https://api.spotify.com/v1/playlists/pl_1/items", "total": 12 }
                    }
                  ],
                  "limit": 20,
                  "offset": 0,
                  "total": 1
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))

            case "/v1/playlists/pl_1/items":
                // Development Mode minimal payload (omits popularity, images, available_markets)
                let body = """
                {
                  "items": [
                    {
                      "added_at": "2026-05-01T12:00:00Z",
                      "item": {
                        "id": "trk_1",
                        "uri": "spotify:track:trk_1",
                        "name": "Midnight Synth",
                        "duration_ms": 215000,
                        "artists": [{ "name": "Neo Wave" }]
                      }
                    }
                  ],
                  "total": 1
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))

            case "/v1/me/library/contains":
                return HTTPResponse(statusCode: 200, body: Data("[true]".utf8))

            case "/v1/me/library":
                return HTTPResponse(statusCode: 200, body: Data())

            case "/v1/me/tracks":
                let body = """
                {
                  "items": [
                    {
                      "added_at": "2026-06-01T08:30:00Z",
                      "track": {
                        "id": "liked_1",
                        "uri": "spotify:track:liked_1",
                        "name": "Liked Anthem",
                        "duration_ms": 198000,
                        "artists": [{ "name": "Neo Artist" }]
                      }
                    }
                  ],
                  "limit": 50,
                  "offset": 0,
                  "total": 1
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))

            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let playlistService = PlaylistService(apiClient: apiClient)
        let libraryService = LibraryService(apiClient: apiClient)

        let playlists = try await playlistService.fetchCurrentUserPlaylists(limit: 20, offset: 0)
        #expect(playlists.items.count == 1)
        #expect(playlists.items.first?.itemCount == 12)

        let items = try await playlistService.fetchPlaylistItems(playlistID: "pl_1", limit: 50, offset: 0)
        #expect(items.items.count == 1)
        #expect(items.items.first?.item?.name == "Midnight Synth")
        #expect(items.items.first?.item?.artistNames == "Neo Wave")

        let savedTracks = try await libraryService.fetchSavedTracks(limit: 50, offset: 0)
        #expect(savedTracks.total == 1)
        #expect(savedTracks.items.first?.track.name == "Liked Anthem")

        let savedMap = try await libraryService.checkSaved(uris: ["spotify:track:trk_1"])
        #expect(savedMap["spotify:track:trk_1"] == true)

        try await libraryService.save(uris: ["spotify:track:trk_1"])
        try await libraryService.remove(uris: ["spotify:track:trk_1"])

        let recorded = await http.requests()
        #expect(recorded.map(\.url.path) == [
            "/v1/me/playlists",
            "/v1/playlists/pl_1/items",
            "/v1/me/tracks",
            "/v1/me/library/contains",
            "/v1/me/library",
            "/v1/me/library"
        ])
        #expect(recorded[3].url.query?.contains("uris=spotify:track:trk_1") == true)
        #expect(recorded[4].method == .put)
        #expect(recorded[5].method == .delete)
    }

    @Test("204 No Content returns nil playback state")
    func handles204NoContent() async throws {
        let (apiClient, _, _) = try makeClient { _, _ in
            HTTPResponse(statusCode: 204, body: Data())
        }
        let playerService = PlayerService(apiClient: apiClient)
        let state = try await playerService.fetchPlaybackState()
        #expect(state == nil)
    }

    @Test("429 QUOTA_EXCEEDED parses Retry-After header and reason")
    func handles429QuotaExceeded() async throws {
        let (apiClient, _, _) = try makeClient { _, _ in
            let body = """
            {
              "error": {
                "status": 429,
                "message": "API rate limit exceeded",
                "reason": "QUOTA_EXCEEDED"
              }
            }
            """
            return HTTPResponse(
                statusCode: 429,
                headers: ["Retry-After": "18"],
                body: Data(body.utf8)
            )
        }

        let playerService = PlayerService(apiClient: apiClient)
        await #expect(throws: SpotifyError.rateLimited(retryAfterSeconds: 18, reason: "QUOTA_EXCEEDED")) {
            _ = try await playerService.fetchPlaybackState()
        }
    }

    @Test("404 NO_ACTIVE_DEVICE maps to SpotifyError.noActiveDevice")
    func handles404NoActiveDevice() async throws {
        let (apiClient, _, _) = try makeClient { _, _ in
            let body = """
            {
              "error": {
                "status": 404,
                "message": "Player command failed: No active device found",
                "reason": "NO_ACTIVE_DEVICE"
              }
            }
            """
            return HTTPResponse(statusCode: 404, body: Data(body.utf8))
        }

        let playerService = PlayerService(apiClient: apiClient)
        await #expect(throws: SpotifyError.noActiveDevice) {
            try await playerService.pause()
        }
    }

    @Test("401 response triggers single-flight refresh and retries request once")
    func retriesOnceAfter401Refresh() async throws {
        let (apiClient, http, _) = try makeClient { request, _ in
            if request.url == SpotifyOAuthConfiguration.tokenURL {
                let tokenJSON = """
                {
                  "access_token": "refreshed_access_token",
                  "token_type": "Bearer",
                  "expires_in": 3600
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(tokenJSON.utf8))
            }

            if request.headers["Authorization"] == "Bearer valid_token" {
                return HTTPResponse(statusCode: 401, body: Data())
            }

            let userJSON = """
            { "id": "neo_user", "display_name": "Neo" }
            """
            return HTTPResponse(statusCode: 200, body: Data(userJSON.utf8))
        }

        let userService = UserService(apiClient: apiClient)
        let user = try await userService.fetchCurrentUser()
        #expect(user.id == "neo_user")
        #expect(user.bestName == "Neo")
        #expect(await http.requestCount() == 3)
    }
}
