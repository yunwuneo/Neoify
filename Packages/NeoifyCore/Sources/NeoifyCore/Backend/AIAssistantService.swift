import Foundation

public protocol AIAssistantServicing: Sendable {
    func fetchStatus() async throws -> AIStatusResponse
    func generatePlaylistDraft(
        prompt: String,
        trackCount: Int,
        useListeningHistory: Bool,
        language: String
    ) async throws -> AIPlaylistDraft
    func fetchEntityInsight(
        spotifyURI: String,
        entityType: AIEntityType,
        title: String,
        artistName: String,
        albumName: String?,
        releaseYear: String?,
        language: String,
        forceRefresh: Bool
    ) async throws -> AIEntityInsight
}

public final class BackendAIAssistantService: AIAssistantServicing, Sendable {
    private let apiClient: any BackendAPIClientProtocol

    public init(apiClient: any BackendAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchStatus() async throws -> AIStatusResponse {
        try await apiClient.send(
            path: "/v1/ai/status",
            method: .get,
            queryItems: [],
            body: nil,
            requiresAuth: true
        )
    }

    public func generatePlaylistDraft(
        prompt: String,
        trackCount: Int = 12,
        useListeningHistory: Bool = true,
        language: String = "zh-CN"
    ) async throws -> AIPlaylistDraft {
        struct DraftRequest: Encodable {
            let prompt: String
            let trackCount: Int
            let useListeningHistory: Bool
            let language: String
        }

        let body = try BackendJSONCoding.makeEncoder().encode(
            DraftRequest(
                prompt: prompt,
                trackCount: max(3, min(30, trackCount)),
                useListeningHistory: useListeningHistory,
                language: language
            )
        )
        return try await apiClient.send(
            path: "/v1/ai/playlist-draft",
            method: .post,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
    }

    public func fetchEntityInsight(
        spotifyURI: String,
        entityType: AIEntityType,
        title: String,
        artistName: String,
        albumName: String? = nil,
        releaseYear: String? = nil,
        language: String = "zh-CN",
        forceRefresh: Bool = false
    ) async throws -> AIEntityInsight {
        struct InsightRequest: Encodable {
            let spotifyUri: String
            let entityType: AIEntityType
            let title: String
            let artistName: String
            let albumName: String?
            let releaseYear: String?
            let language: String
            let forceRefresh: Bool
        }

        let body = try BackendJSONCoding.makeEncoder().encode(
            InsightRequest(
                spotifyUri: spotifyURI,
                entityType: entityType,
                title: title,
                artistName: artistName,
                albumName: albumName,
                releaseYear: releaseYear,
                language: language,
                forceRefresh: forceRefresh
            )
        )
        return try await apiClient.send(
            path: "/v1/ai/insights",
            method: .post,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
    }
}
