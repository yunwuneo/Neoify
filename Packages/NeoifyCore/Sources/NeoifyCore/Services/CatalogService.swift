import Foundation

public protocol CatalogServicing: Sendable {
    func fetchAlbum(id: String) async throws -> SpotifyAlbumDetail
    func fetchAlbumTracks(albumID: String, limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifyTrack>
    func fetchArtist(id: String) async throws -> SpotifyArtist
    func fetchArtistAlbums(
        artistID: String,
        includeGroups: [SpotifyArtistAlbumGroup],
        limit: Int,
        offset: Int
    ) async throws -> SpotifyPaging<SpotifyAlbum>
}

public final class CatalogService: CatalogServicing, Sendable {
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchAlbum(id: String) async throws -> SpotifyAlbumDetail {
        try await apiClient.request(.album(id: id), as: SpotifyAlbumDetail.self)
    }

    public func fetchAlbumTracks(
        albumID: String,
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> SpotifyPaging<SpotifyTrack> {
        try await apiClient.request(
            .albumTracks(albumID: albumID, limit: limit, offset: offset),
            as: SpotifyPaging<SpotifyTrack>.self
        )
    }

    public func fetchArtist(id: String) async throws -> SpotifyArtist {
        try await apiClient.request(.artist(id: id), as: SpotifyArtist.self)
    }

    public func fetchArtistAlbums(
        artistID: String,
        includeGroups: [SpotifyArtistAlbumGroup] = [.album, .single],
        limit: Int = 10,
        offset: Int = 0
    ) async throws -> SpotifyPaging<SpotifyAlbum> {
        try await apiClient.request(
            .artistAlbums(artistID: artistID, includeGroups: includeGroups, limit: limit, offset: offset),
            as: SpotifyPaging<SpotifyAlbum>.self
        )
    }
}
