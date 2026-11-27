import Foundation

public protocol LyricsServicing: Sendable {
    func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics?
}

public final class LRCLIBLyricsService: LyricsServicing, Sendable {
    public static let baseURL = URL(string: "https://lrclib.net")!

    private let httpClient: any HTTPClientProtocol
    private let userAgent: String

    public init(
        httpClient: any HTTPClientProtocol,
        userAgent: String = "Neoify/1.0 (https://github.com/neo/neoify)"
    ) {
        self.httpClient = httpClient
        self.userAgent = userAgent
    }

    public func fetchLyrics(for track: SpotifyTrack) async throws -> TrackLyrics? {
        let primaryArtist = track.artists?.first?.name ?? track.artistNames
        let trackName = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trackName.isEmpty else { return nil }

        // 1. Exact match via /api/get
        if let exact = try await fetchExact(
            trackName: trackName,
            artistName: primaryArtist,
            albumName: track.album?.name,
            durationSeconds: track.durationMs.map { Int(round(Double($0) / 1000.0)) }
        ) {
            return exact
        }

        // 2. Fallback fuzzy search via /api/search
        return try await fetchBySearch(
            trackName: trackName,
            artistName: primaryArtist,
            durationMs: track.durationMs
        )
    }

    private func fetchExact(
        trackName: String,
        artistName: String,
        albumName: String?,
        durationSeconds: Int?
    ) async throws -> TrackLyrics? {
        var components = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/api/get"

        var queryItems = [
            URLQueryItem(name: "track_name", value: trackName),
            URLQueryItem(name: "artist_name", value: artistName)
        ]
        if let albumName, !albumName.isEmpty {
            queryItems.append(URLQueryItem(name: "album_name", value: albumName))
        }
        if let durationSeconds, durationSeconds > 0 {
            queryItems.append(URLQueryItem(name: "duration", value: String(durationSeconds)))
        }
        components?.queryItems = queryItems

        guard let url = components?.url else { return nil }
        let request = HTTPRequest(
            url: url,
            method: .get,
            headers: [
                "Accept": "application/json",
                "User-Agent": userAgent
            ]
        )

        let response = try await httpClient.send(request)
        if response.statusCode == 404 {
            return nil
        }
        guard (200 ... 299).contains(response.statusCode), !response.body.isEmpty else {
            return nil
        }

        let dto = try JSONDecoder().decode(LRCLIBResponseDTO.self, from: response.body)
        return dto.toDomain()
    }

    private func fetchBySearch(
        trackName: String,
        artistName: String,
        durationMs: Int?
    ) async throws -> TrackLyrics? {
        var components = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/api/search"
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: trackName),
            URLQueryItem(name: "artist_name", value: artistName)
        ]

        guard let url = components?.url else { return nil }
        let request = HTTPRequest(
            url: url,
            method: .get,
            headers: [
                "Accept": "application/json",
                "User-Agent": userAgent
            ]
        )

        let response = try await httpClient.send(request)
        guard (200 ... 299).contains(response.statusCode), !response.body.isEmpty else {
            return nil
        }

        let candidates = try JSONDecoder().decode([LRCLIBResponseDTO].self, from: response.body)
        guard !candidates.isEmpty else { return nil }

        let targetSeconds = durationMs.map { Double($0) / 1000.0 }
        let sorted = candidates.sorted { lhs, rhs in
            let lhsSynced = !(lhs.syncedLyrics ?? "").isEmpty
            let rhsSynced = !(rhs.syncedLyrics ?? "").isEmpty
            if lhsSynced != rhsSynced {
                return lhsSynced && !rhsSynced
            }
            if let targetSeconds, let lDur = lhs.duration, let rDur = rhs.duration {
                return abs(lDur - targetSeconds) < abs(rDur - targetSeconds)
            }
            return false
        }

        return sorted.first?.toDomain()
    }
}

private struct LRCLIBResponseDTO: Decodable {
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?

    func toDomain() -> TrackLyrics {
        let lines = syncedLyrics.map { LRCParser.parse($0) } ?? []
        return TrackLyrics(
            trackName: trackName ?? "",
            artistName: artistName ?? "",
            albumName: albumName,
            durationSeconds: duration,
            instrumental: instrumental ?? false,
            syncedLines: lines,
            plainLyrics: plainLyrics
        )
    }
}
