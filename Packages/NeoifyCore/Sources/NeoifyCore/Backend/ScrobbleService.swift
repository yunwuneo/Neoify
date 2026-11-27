import Foundation

public protocol ScrobbleServicing: Sendable {
    func uploadBatch(_ items: [ScrobbleRecord]) async throws -> ScrobbleBatchUploadResponse
    func fetchStats(
        period: ListeningStatsPeriod,
        tzOffsetMinutes: Int,
        limit: Int
    ) async throws -> ListeningStatsResponse
    func fetchRecent(limit: Int) async throws -> [RecentScrobbleItem]
    func fetchTrackStats(trackURI: String) async throws -> TrackListeningStat
}

public final class BackendScrobbleService: ScrobbleServicing, Sendable {
    private let apiClient: any BackendAPIClientProtocol

    public init(apiClient: any BackendAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func uploadBatch(_ items: [ScrobbleRecord]) async throws -> ScrobbleBatchUploadResponse {
        struct BatchPayload: Encodable {
            let items: [ScrobbleRecord]
        }

        let body = try BackendJSONCoding.makeEncoder().encode(BatchPayload(items: items))
        return try await apiClient.send(
            path: "/v1/scrobbles",
            method: .post,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
    }

    public func fetchStats(
        period: ListeningStatsPeriod,
        tzOffsetMinutes: Int = TimeZone.current.secondsFromGMT() / 60,
        limit: Int = 15
    ) async throws -> ListeningStatsResponse {
        try await apiClient.send(
            path: "/v1/scrobbles/stats",
            method: .get,
            queryItems: [
                URLQueryItem(name: "period", value: period.rawValue),
                URLQueryItem(name: "tzOffsetMinutes", value: String(tzOffsetMinutes)),
                URLQueryItem(name: "limit", value: String(limit))
            ],
            body: nil,
            requiresAuth: true
        )
    }

    public func fetchRecent(limit: Int = 30) async throws -> [RecentScrobbleItem] {
        struct RecentEnvelope: Decodable, Sendable {
            let items: [RecentScrobbleItem]
        }
        let response: RecentEnvelope = try await apiClient.send(
            path: "/v1/scrobbles/recent",
            method: .get,
            queryItems: [URLQueryItem(name: "limit", value: String(limit))],
            body: nil,
            requiresAuth: true
        )
        return response.items
    }

    public func fetchTrackStats(trackURI: String) async throws -> TrackListeningStat {
        try await apiClient.send(
            path: "/v1/scrobbles/tracks/stats",
            method: .get,
            queryItems: [URLQueryItem(name: "trackUri", value: trackURI)],
            body: nil,
            requiresAuth: true
        )
    }
}
