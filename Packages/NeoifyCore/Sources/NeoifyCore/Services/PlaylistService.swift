import Foundation

public protocol PlaylistServicing: Sendable {
    func fetchCurrentUserPlaylists(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylist>
    func fetchPlaylistItems(playlistID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyPlaylistItem>
    func createPlaylist(name: String, description: String?, isPublic: Bool) async throws -> SpotifyPlaylist
}

public final class PlaylistService: PlaylistServicing, Sendable {
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchCurrentUserPlaylists(
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> SpotifyPaging<SpotifyPlaylist> {
        try await apiClient.request(
            .currentUserPlaylists(limit: limit, offset: offset),
            as: SpotifyPaging<SpotifyPlaylist>.self
        )
    }

    public func fetchPlaylistItems(
        playlistID: String,
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> SpotifyPaging<SpotifyPlaylistItem> {
        try await apiClient.request(
            .playlistItems(playlistID: playlistID, limit: limit, offset: offset),
            as: SpotifyPaging<SpotifyPlaylistItem>.self
        )
    }

    public func createPlaylist(
        name: String,
        description: String? = nil,
        isPublic: Bool = false
    ) async throws -> SpotifyPlaylist {
        let endpoint = try SpotifyEndpoint.createPlaylist(
            name: name,
            description: description,
            isPublic: isPublic
        )
        return try await apiClient.request(endpoint, as: SpotifyPlaylist.self)
    }
}
