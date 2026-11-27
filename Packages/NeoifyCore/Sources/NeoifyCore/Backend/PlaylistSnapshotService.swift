import Foundation

public protocol PlaylistSnapshotServicing: Sendable {
    func createSnapshot(
        spotifyPlaylistID: String,
        playlistName: String,
        playlistDescription: String?,
        artworkURL: String?,
        spotifySnapshotID: String?,
        note: String?,
        force: Bool,
        items: [PlaylistSnapshotTrackPayload]
    ) async throws -> PlaylistSnapshotCreateResponse

    func listOverviews() async throws -> [PlaylistSnapshotOverview]
    func listSnapshots(spotifyPlaylistID: String) async throws -> [PlaylistSnapshotSummary]
    func fetchSnapshotDetail(
        spotifyPlaylistID: String,
        snapshotID: String
    ) async throws -> PlaylistSnapshotDetail
    func diffSnapshots(
        spotifyPlaylistID: String,
        fromSnapshotID: String,
        toSnapshotID: String
    ) async throws -> PlaylistSnapshotDiff
    func exportSnapshot(
        spotifyPlaylistID: String,
        snapshotID: String,
        format: PlaylistSnapshotExportFormat
    ) async throws -> String
}

public final class BackendPlaylistSnapshotService: PlaylistSnapshotServicing, Sendable {
    private let apiClient: any BackendAPIClientProtocol

    public init(apiClient: any BackendAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func createSnapshot(
        spotifyPlaylistID: String,
        playlistName: String,
        playlistDescription: String?,
        artworkURL: String?,
        spotifySnapshotID: String?,
        note: String?,
        force: Bool = false,
        items: [PlaylistSnapshotTrackPayload]
    ) async throws -> PlaylistSnapshotCreateResponse {
        struct CreatePayload: Encodable {
            let playlistName: String
            let playlistDescription: String?
            let artworkUrl: String?
            let spotifySnapshotId: String?
            let note: String?
            let force: Bool
            let items: [PlaylistSnapshotTrackPayload]
        }

        let encodedID = spotifyPlaylistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? spotifyPlaylistID
        let body = try BackendJSONCoding.makeEncoder().encode(
            CreatePayload(
                playlistName: playlistName,
                playlistDescription: playlistDescription,
                artworkUrl: artworkURL,
                spotifySnapshotId: spotifySnapshotID,
                note: note,
                force: force,
                items: items
            )
        )
        return try await apiClient.send(
            path: "/v1/playlists/\(encodedID)/snapshots",
            method: .post,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
    }

    public func listOverviews() async throws -> [PlaylistSnapshotOverview] {
        struct OverviewEnvelope: Decodable, Sendable {
            let playlists: [PlaylistSnapshotOverview]
        }
        let response: OverviewEnvelope = try await apiClient.send(
            path: "/v1/playlists/snapshots",
            method: .get,
            queryItems: [],
            body: nil,
            requiresAuth: true
        )
        return response.playlists
    }

    public func listSnapshots(spotifyPlaylistID: String) async throws -> [PlaylistSnapshotSummary] {
        struct ListEnvelope: Decodable, Sendable {
            let snapshots: [PlaylistSnapshotSummary]
        }
        let encodedID = spotifyPlaylistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? spotifyPlaylistID
        let response: ListEnvelope = try await apiClient.send(
            path: "/v1/playlists/\(encodedID)/snapshots",
            method: .get,
            queryItems: [],
            body: nil,
            requiresAuth: true
        )
        return response.snapshots
    }

    public func fetchSnapshotDetail(
        spotifyPlaylistID: String,
        snapshotID: String
    ) async throws -> PlaylistSnapshotDetail {
        struct DetailEnvelope: Decodable, Sendable {
            let snapshot: PlaylistSnapshotDetail
        }
        let encodedID = spotifyPlaylistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? spotifyPlaylistID
        let encodedSnap = snapshotID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? snapshotID
        let response: DetailEnvelope = try await apiClient.send(
            path: "/v1/playlists/\(encodedID)/snapshots/\(encodedSnap)",
            method: .get,
            queryItems: [],
            body: nil,
            requiresAuth: true
        )
        return response.snapshot
    }

    public func diffSnapshots(
        spotifyPlaylistID: String,
        fromSnapshotID: String,
        toSnapshotID: String
    ) async throws -> PlaylistSnapshotDiff {
        let encodedID = spotifyPlaylistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? spotifyPlaylistID
        return try await apiClient.send(
            path: "/v1/playlists/\(encodedID)/snapshots/diff",
            method: .get,
            queryItems: [
                URLQueryItem(name: "from", value: fromSnapshotID),
                URLQueryItem(name: "to", value: toSnapshotID)
            ],
            body: nil,
            requiresAuth: true
        )
    }

    public func exportSnapshot(
        spotifyPlaylistID: String,
        snapshotID: String,
        format: PlaylistSnapshotExportFormat
    ) async throws -> String {
        let encodedID = spotifyPlaylistID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? spotifyPlaylistID
        let encodedSnap = snapshotID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? snapshotID
        let data = try await apiClient.sendRaw(
            path: "/v1/playlists/\(encodedID)/snapshots/\(encodedSnap)/export",
            method: .get,
            queryItems: [URLQueryItem(name: "format", value: format.rawValue)],
            body: nil,
            requiresAuth: true
        )
        guard let text = String(data: data, encoding: .utf8) else {
            throw BackendError.decodingFailed("Export payload is not valid UTF-8 text.")
        }
        return text
    }
}
