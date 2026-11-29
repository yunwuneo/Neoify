import Foundation

public struct SpotifyEndpoint: Sendable, Equatable {
    public static let apiBaseURL = URL(string: "https://api.spotify.com")!

    public let path: String
    public let method: HTTPMethod
    public let queryItems: [URLQueryItem]
    public let body: Data?

    public init(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) {
        self.path = path
        self.method = method
        self.queryItems = queryItems
        self.body = body
    }

    public func makeURLRequest(accessToken: String) throws -> HTTPRequest {
        var components = URLComponents(url: Self.apiBaseURL, resolvingAgainstBaseURL: false)
        components?.path = path
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        guard let url = components?.url else {
            throw SpotifyError.transportError("Invalid Spotify endpoint path: \(path)")
        }

        var headers: [String: String] = [
            "Authorization": "Bearer \(accessToken)",
            "Accept": "application/json"
        ]
        if body != nil {
            headers["Content-Type"] = "application/json"
        }

        return HTTPRequest(url: url, method: method, headers: headers, body: body)
    }
}

// MARK: - 2026 Standard Spotify Web API Endpoints

public extension SpotifyEndpoint {
    static var currentUser: SpotifyEndpoint {
        SpotifyEndpoint(path: "/v1/me", method: .get)
    }

    static func currentUserPlaylists(limit: Int = 20, offset: Int = 0) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/playlists",
            method: .get,
            queryItems: [
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    static func createPlaylist(
        name: String,
        description: String? = nil,
        isPublic: Bool = false
    ) throws -> SpotifyEndpoint {
        struct Body: Encodable {
            let name: String
            let description: String?
            let `public`: Bool
        }
        let data = try JSONEncoder().encode(
            Body(name: name, description: description, public: isPublic)
        )
        return SpotifyEndpoint(path: "/v1/me/playlists", method: .post, body: data)
    }

    /// 2026 standard endpoint: `/v1/playlists/{id}/items` (replaces deprecated `/tracks`).
    static func playlistItems(
        playlistID: String,
        limit: Int = 50,
        offset: Int = 0
    ) -> SpotifyEndpoint {
        let escapedID = playlistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? playlistID
        return SpotifyEndpoint(
            path: "/v1/playlists/\(escapedID)/items",
            method: .get,
            queryItems: [
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    /// 2026 standard endpoint: `POST /v1/playlists/{id}/items`.
    static func addPlaylistItems(
        playlistID: String,
        uris: [String],
        position: Int? = nil
    ) throws -> SpotifyEndpoint {
        struct Body: Encodable {
            let uris: [String]
            let position: Int?
        }
        let escapedID = playlistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? playlistID
        let data = try JSONEncoder().encode(Body(uris: uris, position: position))
        return SpotifyEndpoint(path: "/v1/playlists/\(escapedID)/items", method: .post, body: data)
    }

    /// 2026 standard endpoint: `DELETE /v1/playlists/{id}/items`.
    static func removePlaylistItems(
        playlistID: String,
        uris: [String],
        snapshotID: String? = nil
    ) throws -> SpotifyEndpoint {
        struct ItemURI: Encodable {
            let uri: String
        }
        struct Body: Encodable {
            let items: [ItemURI]
            let snapshot_id: String?
        }
        let escapedID = playlistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? playlistID
        let data = try JSONEncoder().encode(
            Body(items: uris.map(ItemURI.init(uri:)), snapshot_id: snapshotID)
        )
        return SpotifyEndpoint(path: "/v1/playlists/\(escapedID)/items", method: .delete, body: data)
    }

    /// 2026 Development Mode safe search: clamps `limit` to `1...10`.
    static func search(
        query: String,
        types: [SpotifySearchType] = SpotifySearchType.allCases,
        limit: Int = 10,
        offset: Int = 0
    ) -> SpotifyEndpoint {
        let resolvedTypes = types.isEmpty ? SpotifySearchType.allCases : types
        let typeParam = resolvedTypes.map(\.rawValue).joined(separator: ",")
        return SpotifyEndpoint(
            path: "/v1/search",
            method: .get,
            queryItems: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "type", value: typeParam),
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 10)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    /// Single album details (`GET /v1/albums/{id}`). Note: bulk `GET /v1/albums` was removed in 2026 Development Mode.
    static func album(id: String) -> SpotifyEndpoint {
        let escapedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return SpotifyEndpoint(path: "/v1/albums/\(escapedID)", method: .get)
    }

    /// Paginated tracks of an album (`GET /v1/albums/{id}/tracks`).
    static func albumTracks(albumID: String, limit: Int = 50, offset: Int = 0) -> SpotifyEndpoint {
        let escapedID = albumID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? albumID
        return SpotifyEndpoint(
            path: "/v1/albums/\(escapedID)/tracks",
            method: .get,
            queryItems: [
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    /// Single artist details (`GET /v1/artists/{id}`). Note: bulk `GET /v1/artists` and `/top-tracks` were removed in 2026 Development Mode.
    static func artist(id: String) -> SpotifyEndpoint {
        let escapedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return SpotifyEndpoint(path: "/v1/artists/\(escapedID)", method: .get)
    }

    /// 2026 Development Mode safe artist discography (`GET /v1/artists/{id}/albums`): clamps `limit` to `1...10`.
    static func artistAlbums(
        artistID: String,
        includeGroups: [SpotifyArtistAlbumGroup] = [.album, .single],
        limit: Int = 10,
        offset: Int = 0
    ) -> SpotifyEndpoint {
        let escapedID = artistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? artistID
        let resolvedGroups = includeGroups.isEmpty ? [.album, .single] : includeGroups
        let groupsValue = resolvedGroups.map(\.rawValue).joined(separator: ",")
        return SpotifyEndpoint(
            path: "/v1/artists/\(escapedID)/albums",
            method: .get,
            queryItems: [
                URLQueryItem(name: "include_groups", value: groupsValue),
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 10)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    /// Paginated listing of the current user's Liked Songs (`GET /v1/me/tracks`).
    /// Note: Saving, removing, and checking saved status use `/v1/me/library` and `/v1/me/library/contains`.
    static func savedTracks(limit: Int = 50, offset: Int = 0) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/tracks",
            method: .get,
            queryItems: [
                URLQueryItem(name: "limit", value: String(max(1, min(limit, 50)))),
                URLQueryItem(name: "offset", value: String(max(0, offset)))
            ]
        )
    }

    /// 2026 standard endpoint: `GET /v1/me/library/contains?uris=...`
    static func libraryContains(uris: [String]) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/library/contains",
            method: .get,
            queryItems: [
                URLQueryItem(name: "uris", value: uris.joined(separator: ","))
            ]
        )
    }

    /// 2026 standard endpoint: `PUT /v1/me/library?uris=...`
    static func saveToLibrary(uris: [String]) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/library",
            method: .put,
            queryItems: [
                URLQueryItem(name: "uris", value: uris.joined(separator: ","))
            ]
        )
    }

    /// 2026 standard endpoint: `DELETE /v1/me/library?uris=...`
    static func removeFromLibrary(uris: [String]) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/library",
            method: .delete,
            queryItems: [
                URLQueryItem(name: "uris", value: uris.joined(separator: ","))
            ]
        )
    }

    static var playbackState: SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/player",
            method: .get,
            queryItems: [URLQueryItem(name: "additional_types", value: "track,episode")]
        )
    }

    static var availableDevices: SpotifyEndpoint {
        SpotifyEndpoint(path: "/v1/me/player/devices", method: .get)
    }

    static func transferPlayback(deviceID: String, play: Bool = true) throws -> SpotifyEndpoint {
        struct Body: Encodable {
            let device_ids: [String]
            let play: Bool
        }
        let data = try JSONEncoder().encode(Body(device_ids: [deviceID], play: play))
        return SpotifyEndpoint(path: "/v1/me/player", method: .put, body: data)
    }

    static func startOrResumePlayback(
        deviceID: String? = nil,
        contextURI: String? = nil,
        uris: [String]? = nil,
        offsetURI: String? = nil,
        offsetPosition: Int? = nil,
        positionMs: Int? = nil
    ) throws -> SpotifyEndpoint {
        struct OffsetBody: Encodable {
            let uri: String?
            let position: Int?
        }
        struct PlayBody: Encodable {
            let context_uri: String?
            let uris: [String]?
            let offset: OffsetBody?
            let position_ms: Int?
        }

        var queryItems: [URLQueryItem] = []
        if let deviceID, !deviceID.isEmpty {
            queryItems.append(URLQueryItem(name: "device_id", value: deviceID))
        }

        let offset: OffsetBody? = (offsetURI != nil || offsetPosition != nil)
            ? OffsetBody(uri: offsetURI, position: offsetPosition)
            : nil

        let hasPayload = contextURI != nil || uris != nil || offset != nil || positionMs != nil
        let bodyData = hasPayload
            ? try JSONEncoder().encode(
                PlayBody(
                    context_uri: contextURI,
                    uris: uris,
                    offset: offset,
                    position_ms: positionMs
                )
            )
            : nil

        return SpotifyEndpoint(
            path: "/v1/me/player/play",
            method: .put,
            queryItems: queryItems,
            body: bodyData
        )
    }

    static func pausePlayback(deviceID: String? = nil) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/player/pause",
            method: .put,
            queryItems: deviceQuery(deviceID)
        )
    }

    static func skipToNext(deviceID: String? = nil) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/player/next",
            method: .post,
            queryItems: deviceQuery(deviceID)
        )
    }

    static func skipToPrevious(deviceID: String? = nil) -> SpotifyEndpoint {
        SpotifyEndpoint(
            path: "/v1/me/player/previous",
            method: .post,
            queryItems: deviceQuery(deviceID)
        )
    }

    static func seek(positionMs: Int, deviceID: String? = nil) -> SpotifyEndpoint {
        var items = [URLQueryItem(name: "position_ms", value: String(max(0, positionMs)))]
        items.append(contentsOf: deviceQuery(deviceID))
        return SpotifyEndpoint(path: "/v1/me/player/seek", method: .put, queryItems: items)
    }

    static func setRepeatMode(state: String, deviceID: String? = nil) -> SpotifyEndpoint {
        var items = [URLQueryItem(name: "state", value: state)]
        items.append(contentsOf: deviceQuery(deviceID))
        return SpotifyEndpoint(path: "/v1/me/player/repeat", method: .put, queryItems: items)
    }

    static func setVolume(percent: Int, deviceID: String? = nil) -> SpotifyEndpoint {
        let clamped = max(0, min(100, percent))
        var items = [URLQueryItem(name: "volume_percent", value: String(clamped))]
        items.append(contentsOf: deviceQuery(deviceID))
        return SpotifyEndpoint(path: "/v1/me/player/volume", method: .put, queryItems: items)
    }

    static func setShuffle(state: Bool, deviceID: String? = nil) -> SpotifyEndpoint {
        var items = [URLQueryItem(name: "state", value: state ? "true" : "false")]
        items.append(contentsOf: deviceQuery(deviceID))
        return SpotifyEndpoint(path: "/v1/me/player/shuffle", method: .put, queryItems: items)
    }

    static var playbackQueue: SpotifyEndpoint {
        SpotifyEndpoint(path: "/v1/me/player/queue", method: .get)
    }

    /// Fetch up to 50 recently played tracks (`GET /v1/me/player/recently-played`).
    /// Used for low-cost background/offline listening history backfill.
    static func recentlyPlayed(
        limit: Int = 50,
        afterMs: Int64? = nil,
        beforeMs: Int64? = nil
    ) -> SpotifyEndpoint {
        var items = [URLQueryItem(name: "limit", value: String(max(1, min(limit, 50))))]
        if let afterMs {
            items.append(URLQueryItem(name: "after", value: String(afterMs)))
        } else if let beforeMs {
            items.append(URLQueryItem(name: "before", value: String(beforeMs)))
        }
        return SpotifyEndpoint(
            path: "/v1/me/player/recently-played",
            method: .get,
            queryItems: items
        )
    }

    static func addToQueue(uri: String, deviceID: String? = nil) -> SpotifyEndpoint {
        var items = [URLQueryItem(name: "uri", value: uri)]
        items.append(contentsOf: deviceQuery(deviceID))
        return SpotifyEndpoint(path: "/v1/me/player/queue", method: .post, queryItems: items)
    }

    private static func deviceQuery(_ deviceID: String?) -> [URLQueryItem] {
        guard let deviceID, !deviceID.isEmpty else { return [] }
        return [URLQueryItem(name: "device_id", value: deviceID)]
    }
}
