import Foundation

public protocol EnhancedLyricsServicing: LyricsServicing {
    func saveOverride(
        trackURI: String,
        offsetMs: Int,
        customSyncedLyrics: String?,
        customPlainLyrics: String?,
        bilingualLyrics: String?
    ) async throws -> UserLyricsOverridePayload
    func deleteOverride(trackURI: String) async throws
}

/// Resolves lyrics via the self-hosted Neoify backend lyrics center (cached LRCLIB + offset_ms +
/// custom/bilingual overrides) when signed in, and seamlessly falls back to direct LRCLIB when
/// signed out, offline, or not found on the backend.
public final class BackendEnhancedLyricsService: EnhancedLyricsServicing, Sendable {
    private let apiClient: any BackendAPIClientProtocol
    private let fallbackDirectService: any LyricsServicing
    private let isBackendAvailable: @Sendable () async -> Bool

    public init(
        apiClient: any BackendAPIClientProtocol,
        fallbackDirectService: any LyricsServicing,
        isBackendAvailable: @escaping @Sendable () async -> Bool
    ) {
        self.apiClient = apiClient
        self.fallbackDirectService = fallbackDirectService
        self.isBackendAvailable = isBackendAvailable
    }

    public func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics? {
        if await isBackendAvailable() {
            let primaryArtist = track.artists?.first?.name ?? track.artistNames
            var queryItems = [
                URLQueryItem(name: "trackUri", value: track.uri),
                URLQueryItem(name: "trackName", value: track.name),
                URLQueryItem(name: "artistName", value: primaryArtist)
            ]
            if let albumName = track.album?.name, !albumName.isEmpty {
                queryItems.append(URLQueryItem(name: "albumName", value: albumName))
            }
            if let durationMs = track.durationMs, durationMs > 0 {
                queryItems.append(
                    URLQueryItem(name: "durationSeconds", value: String(Int(round(Double(durationMs) / 1000.0))))
                )
            }

            if let payload: EnhancedLyricsPayload = try? await apiClient.send(
                path: "/v1/lyrics",
                method: .get,
                queryItems: queryItems,
                body: nil,
                requiresAuth: true
            ), let enhanced = payload.toTrackLyrics() {
                return enhanced
            }
        }

        // Seamless fallback to direct LRCLIB
        return try await fallbackDirectService.fetchLyrics(for: track)
    }

    public func saveOverride(
        trackURI: String,
        offsetMs: Int,
        customSyncedLyrics: String?,
        customPlainLyrics: String?,
        bilingualLyrics: String?
    ) async throws -> UserLyricsOverridePayload {
        struct OverrideRequest: Encodable {
            let trackUri: String
            let offsetMs: Int
            let customSyncedLyrics: String?
            let customPlainLyrics: String?
            let bilingualLyrics: String?
        }
        struct ResponseEnvelope: Decodable, Sendable {
            let override: UserLyricsOverridePayload
        }

        let body = try BackendJSONCoding.makeEncoder().encode(
            OverrideRequest(
                trackUri: trackURI,
                offsetMs: offsetMs,
                customSyncedLyrics: customSyncedLyrics,
                customPlainLyrics: customPlainLyrics,
                bilingualLyrics: bilingualLyrics
            )
        )
        let response: ResponseEnvelope = try await apiClient.send(
            path: "/v1/lyrics/override",
            method: .put,
            queryItems: [],
            body: body,
            requiresAuth: true
        )
        return response.override
    }

    public func deleteOverride(trackURI: String) async throws {
        try await apiClient.sendVoid(
            path: "/v1/lyrics/override",
            method: .delete,
            queryItems: [URLQueryItem(name: "trackUri", value: trackURI)],
            body: nil,
            requiresAuth: true
        )
    }
}
