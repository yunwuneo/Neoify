import Foundation

public protocol SearchServicing: Sendable {
    func search(
        query: String,
        types: [SpotifySearchType],
        limit: Int,
        offset: Int
    ) async throws -> SpotifySearchResponse
}

public final class SearchService: SearchServicing, Sendable {
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func search(
        query: String,
        types: [SpotifySearchType] = SpotifySearchType.allCases,
        limit: Int = 10,
        offset: Int = 0
    ) async throws -> SpotifySearchResponse {
        try await apiClient.request(
            .search(query: query, types: types, limit: limit, offset: offset),
            as: SpotifySearchResponse.self
        )
    }
}
