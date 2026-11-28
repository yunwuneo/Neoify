import CryptoKit
import Foundation

// MARK: - Scrobbling & Listening Archive Models

public struct ScrobbleRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { idempotencyKey }

    public let idempotencyKey: String
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let artistId: String?
    public let albumName: String?
    public let albumId: String?
    public let artworkUrl: String?
    public let durationMs: Int
    public let listenedMs: Int
    public let startedAt: Date
    public let playedAt: Date
    public let deviceName: String?

    public init(
        idempotencyKey: String,
        trackUri: String,
        trackName: String,
        artistName: String,
        artistId: String? = nil,
        albumName: String? = nil,
        albumId: String? = nil,
        artworkUrl: String? = nil,
        durationMs: Int,
        listenedMs: Int,
        startedAt: Date,
        playedAt: Date,
        deviceName: String? = nil
    ) {
        self.idempotencyKey = idempotencyKey
        self.trackUri = trackUri
        self.trackName = trackName
        self.artistName = artistName
        self.artistId = artistId
        self.albumName = albumName
        self.albumId = albumId
        self.artworkUrl = artworkUrl
        self.durationMs = durationMs
        self.listenedMs = listenedMs
        self.startedAt = startedAt
        self.playedAt = playedAt
        self.deviceName = deviceName
    }

    public static func makeIdempotencyKey(trackURI: String, startedAt: Date) -> String {
        let epochSeconds = Int(startedAt.timeIntervalSince1970)
        return "\(trackURI)#\(epochSeconds)"
    }
}

public struct ScrobbleBatchUploadResponse: Codable, Sendable, Equatable {
    public let accepted: Int
    public let inserted: Int
    public let duplicates: Int

    public init(accepted: Int, inserted: Int, duplicates: Int) {
        self.accepted = accepted
        self.inserted = inserted
        self.duplicates = duplicates
    }
}

public enum ListeningStatsPeriod: String, CaseIterable, Sendable, Equatable, Identifiable {
    case day
    case week
    case month
    case year
    case all

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .day: return "今日"
        case .week: return "近 7 天"
        case .month: return "近 30 天"
        case .year: return "近一年"
        case .all: return "全部"
        }
    }
}

public struct ListeningStatsSummary: Codable, Sendable, Equatable {
    public let totalPlays: Int
    public let totalListenedMs: Int
    public let uniqueTracks: Int
    public let uniqueArtists: Int
    public let uniqueAlbums: Int
    public let activeDays: Int
    public let currentStreakDays: Int

    public init(
        totalPlays: Int,
        totalListenedMs: Int,
        uniqueTracks: Int,
        uniqueArtists: Int,
        uniqueAlbums: Int,
        activeDays: Int,
        currentStreakDays: Int
    ) {
        self.totalPlays = totalPlays
        self.totalListenedMs = totalListenedMs
        self.uniqueTracks = uniqueTracks
        self.uniqueArtists = uniqueArtists
        self.uniqueAlbums = uniqueAlbums
        self.activeDays = activeDays
        self.currentStreakDays = currentStreakDays
    }
}

public struct ListeningHeatmapDay: Codable, Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String
    public let playCount: Int
    public let listenedMs: Int

    public init(date: String, playCount: Int, listenedMs: Int) {
        self.date = date
        self.playCount = playCount
        self.listenedMs = listenedMs
    }
}

public struct TopTrackStat: Codable, Sendable, Equatable, Identifiable {
    public var id: String { trackUri }
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let artistId: String?
    public let albumName: String?
    public let albumId: String?
    public let artworkUrl: String?
    public let playCount: Int
    public let totalListenedMs: Int
    public let firstDiscoveredAt: Date
    public let lastPlayedAt: Date

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct TopArtistStat: Codable, Sendable, Equatable, Identifiable {
    public var id: String { artistId ?? artistName.lowercased() }
    public let artistName: String
    public let artistId: String?
    public let artworkUrl: String?
    public let playCount: Int
    public let totalListenedMs: Int
    public let uniqueTracks: Int
    public let firstDiscoveredAt: Date

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct TopAlbumStat: Codable, Sendable, Equatable, Identifiable {
    public var id: String { albumId ?? "\(albumName.lowercased())::\(artistName.lowercased())" }
    public let albumName: String
    public let albumId: String?
    public let artistName: String
    public let artworkUrl: String?
    public let playCount: Int
    public let totalListenedMs: Int
    public let firstDiscoveredAt: Date

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct ListeningStatsResponse: Codable, Sendable, Equatable {
    public let period: String
    public let rangeStart: Date?
    public let rangeEnd: Date
    public let summary: ListeningStatsSummary
    public let heatmap: [ListeningHeatmapDay]
    public let topTracks: [TopTrackStat]
    public let topArtists: [TopArtistStat]
    public let topAlbums: [TopAlbumStat]
}

public struct RecentScrobbleItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let artistId: String?
    public let albumName: String?
    public let albumId: String?
    public let artworkUrl: String?
    public let durationMs: Int
    public let listenedMs: Int
    public let startedAt: Date
    public let playedAt: Date
    public let deviceName: String?
    public let totalPlayCount: Int
    public let firstDiscoveredAt: Date

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct TrackListeningStat: Codable, Sendable, Equatable {
    public let trackUri: String
    public let playCount: Int
    public let totalListenedMs: Int
    public let firstDiscoveredAt: Date?
    public let lastPlayedAt: Date?
}

// MARK: - Playlist Snapshot Models

public struct PlaylistSnapshotTrackPayload: Codable, Sendable, Equatable {
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let durationMs: Int?
    public let artworkUrl: String?
    public let isAvailable: Bool
    public let addedAt: Date?

    public init(
        trackUri: String,
        trackName: String,
        artistName: String,
        albumName: String? = nil,
        durationMs: Int? = nil,
        artworkUrl: String? = nil,
        isAvailable: Bool = true,
        addedAt: Date? = nil
    ) {
        self.trackUri = trackUri
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.durationMs = durationMs
        self.artworkUrl = artworkUrl
        self.isAvailable = isAvailable
        self.addedAt = addedAt
    }

    public static func from(playlistItem: SpotifyPlaylistItem) -> PlaylistSnapshotTrackPayload? {
        guard let track = playlistItem.item else { return nil }
        return from(track: track, addedAt: playlistItem.addedAt)
    }

    static func from(savedTrack: SpotifySavedTrack) -> PlaylistSnapshotTrackPayload {
        from(track: savedTrack.track, addedAt: savedTrack.addedAt)
    }

    private static func from(track: SpotifyTrack, addedAt: String?) -> PlaylistSnapshotTrackPayload {
        let trimmedName = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = !(track.isLocal ?? false) && !trimmedName.isEmpty
        let parsedAddedAt = addedAt.flatMap { raw -> Date? in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: raw)
        }
        return PlaylistSnapshotTrackPayload(
            trackUri: track.uri,
            trackName: track.name,
            artistName: track.artistNames,
            albumName: track.album?.name,
            durationMs: track.effectiveDurationMs > 0 ? track.effectiveDurationMs : nil,
            artworkUrl: track.artworkURL?.absoluteString,
            isAvailable: available,
            addedAt: parsedAddedAt
        )
    }
}

public enum PlaylistSnapshotHasher {
    /// Mirrors the backend SHA-256 canonical content hash algorithm for incremental snapshot deduplication.
    public static func contentHash(for items: [PlaylistSnapshotTrackPayload]) -> String {
        let canonical = items.map { item in
            let available = item.isAvailable ? "1" : "0"
            return "\(item.trackUri.trimmingCharacters(in: .whitespacesAndNewlines))|\(item.trackName.trimmingCharacters(in: .whitespacesAndNewlines))|\(item.artistName.trimmingCharacters(in: .whitespacesAndNewlines))|\(available)"
        }.joined(separator: "\n")

        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public struct PlaylistSnapshotSummary: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let spotifyPlaylistId: String
    public let playlistName: String
    public let playlistDescription: String?
    public let artworkUrl: String?
    public let spotifySnapshotId: String?
    public let contentHash: String
    public let version: Int
    public let trackCount: Int
    public let note: String?
    public let createdAt: Date

    public var shortHash: String {
        String(contentHash.prefix(8))
    }

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct PlaylistSnapshotItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(position)-\(trackUri)" }
    public let position: Int
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let durationMs: Int?
    public let artworkUrl: String?
    public let isAvailable: Bool
    public let addedAt: Date?
}

public struct PlaylistSnapshotDetail: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let spotifyPlaylistId: String
    public let playlistName: String
    public let playlistDescription: String?
    public let artworkUrl: String?
    public let spotifySnapshotId: String?
    public let contentHash: String
    public let version: Int
    public let trackCount: Int
    public let note: String?
    public let createdAt: Date
    public let items: [PlaylistSnapshotItem]
}

public struct PlaylistSnapshotOverview: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String { spotifyPlaylistId }
    public let spotifyPlaylistId: String
    public let playlistName: String
    public let artworkUrl: String?
    public let latestSnapshotId: String
    public let latestVersion: Int
    public let snapshotCount: Int
    public let latestTrackCount: Int
    public let latestContentHash: String
    public let lastSnapshotAt: Date

    public var artworkURL: URL? {
        artworkUrl.flatMap(URL.init(string:))
    }
}

public struct PlaylistSnapshotCreateResponse: Codable, Sendable, Equatable {
    public let created: Bool
    public let deduplicated: Bool
    public let snapshot: PlaylistSnapshotSummary
}

public struct PlaylistSnapshotDiffEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(trackUri)-\(fromPosition ?? -1)-\(toPosition ?? -1)" }
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let durationMs: Int?
    public let artworkUrl: String?
    public let fromPosition: Int?
    public let toPosition: Int?
    public let reason: String?
}

public struct PlaylistSnapshotDiffSummary: Codable, Sendable, Equatable {
    public let fromTrackCount: Int
    public let toTrackCount: Int
    public let addedCount: Int
    public let removedCount: Int
    public let suspectedUnavailableCount: Int
    public let unchangedCount: Int
}

public struct PlaylistSnapshotDiff: Codable, Sendable, Equatable {
    public let spotifyPlaylistId: String
    public let fromSnapshot: PlaylistSnapshotSummary
    public let toSnapshot: PlaylistSnapshotSummary
    public let summary: PlaylistSnapshotDiffSummary
    public let added: [PlaylistSnapshotDiffEntry]
    public let removed: [PlaylistSnapshotDiffEntry]
    public let suspectedUnavailable: [PlaylistSnapshotDiffEntry]
}

public enum PlaylistSnapshotExportFormat: String, CaseIterable, Sendable, Identifiable {
    case markdown
    case json

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown (.md)"
        case .json: return "JSON (.json)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .json: return "json"
        }
    }
}
