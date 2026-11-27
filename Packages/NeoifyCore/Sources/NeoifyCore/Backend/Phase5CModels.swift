import Foundation

// MARK: - Cloud Sync Models

public struct SyncPreferencesPayload: Codable, Sendable, Equatable {
    public var dynamicAmbientEnabled: Bool?
    public var hapticsEnabled: Bool?
    public var showRemainingTime: Bool?
    public var libraryGridLayout: Bool?
    public var desktopSplitStageEnabled: Bool?

    public init(
        dynamicAmbientEnabled: Bool? = nil,
        hapticsEnabled: Bool? = nil,
        showRemainingTime: Bool? = nil,
        libraryGridLayout: Bool? = nil,
        desktopSplitStageEnabled: Bool? = nil
    ) {
        self.dynamicAmbientEnabled = dynamicAmbientEnabled
        self.hapticsEnabled = hapticsEnabled
        self.showRemainingTime = showRemainingTime
        self.libraryGridLayout = libraryGridLayout
        self.desktopSplitStageEnabled = desktopSplitStageEnabled
    }
}

public struct PlaylistGroupItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public var name: String
    public var playlistIds: [String]
    public var pinned: Bool
    public var order: Int

    public init(
        id: String = UUID().uuidString,
        name: String,
        playlistIds: [String] = [],
        pinned: Bool = false,
        order: Int = 0
    ) {
        self.id = id
        self.name = name
        self.playlistIds = playlistIds
        self.pinned = pinned
        self.order = order
    }
}

public struct CloudSyncState: Codable, Sendable, Equatable {
    public let version: Int
    public let preferences: SyncPreferencesPayload
    public let deviceAliases: [String: String]
    public let playlistGroups: [PlaylistGroupItem]
    public let pinnedPlaylistIds: [String]
    public let updatedAt: Date

    public init(
        version: Int = 0,
        preferences: SyncPreferencesPayload = SyncPreferencesPayload(),
        deviceAliases: [String: String] = [:],
        playlistGroups: [PlaylistGroupItem] = [],
        pinnedPlaylistIds: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.version = version
        self.preferences = preferences
        self.deviceAliases = deviceAliases
        self.playlistGroups = playlistGroups
        self.pinnedPlaylistIds = pinnedPlaylistIds
        self.updatedAt = updatedAt
    }
}

public struct TrackBookmarkItem: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let positionMs: Int
    public let label: String
    public let createdAt: Date

    public init(
        id: String = UUID().uuidString,
        positionMs: Int,
        label: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.positionMs = max(0, positionMs)
        self.label = label
        self.createdAt = createdAt
    }
}

public struct TrackNoteItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let trackUri: String
    public let trackName: String?
    public let artistName: String?
    public let note: String
    public let bookmarks: [TrackBookmarkItem]
    public let version: Int
    public let updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        trackUri: String,
        trackName: String? = nil,
        artistName: String? = nil,
        note: String = "",
        bookmarks: [TrackBookmarkItem] = [],
        version: Int = 1,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.trackUri = trackUri
        self.trackName = trackName
        self.artistName = artistName
        self.note = note
        self.bookmarks = bookmarks
        self.version = version
        self.updatedAt = updatedAt
    }
}

public struct SyncPullResponse: Codable, Sendable, Equatable {
    public let notModified: Bool
    public let state: CloudSyncState
    public let trackNotes: [TrackNoteItem]
}

// MARK: - Enhanced Lyrics Models

public struct EnhancedLyricsPayload: Codable, Sendable, Equatable {
    public let found: Bool
    public let trackUri: String
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let durationSeconds: Int?
    public let instrumental: Bool
    public let syncedLyrics: String?
    public let plainLyrics: String?
    public let bilingualLyrics: String?
    public let offsetMs: Int
    public let source: String
    public let hasUserOverride: Bool
    public let cacheHit: Bool

    public func toTrackLyrics() -> TrackLyrics? {
        guard found else { return nil }
        let synced = syncedLyrics.map { LRCParser.parse($0) } ?? []
        let bilingualParsed = bilingualLyrics.map { LRCParser.parse($0) } ?? []
        let bilingualPlain = bilingualParsed.isEmpty ? bilingualLyrics : nil
        return TrackLyrics(
            trackName: trackName,
            artistName: artistName,
            albumName: albumName,
            durationSeconds: durationSeconds.map(Double.init),
            instrumental: instrumental,
            syncedLines: synced,
            plainLyrics: plainLyrics,
            offsetMs: offsetMs,
            bilingualLines: bilingualParsed,
            bilingualPlainLyrics: bilingualPlain,
            source: source,
            hasUserOverride: hasUserOverride
        )
    }
}

public struct UserLyricsOverridePayload: Codable, Sendable, Equatable {
    public let trackUri: String
    public let offsetMs: Int
    public let customSyncedLyrics: String?
    public let customPlainLyrics: String?
    public let bilingualLyrics: String?
    public let updatedAt: Date?

    public init(
        trackUri: String,
        offsetMs: Int = 0,
        customSyncedLyrics: String? = nil,
        customPlainLyrics: String? = nil,
        bilingualLyrics: String? = nil,
        updatedAt: Date? = nil
    ) {
        self.trackUri = trackUri
        self.offsetMs = offsetMs
        self.customSyncedLyrics = customSyncedLyrics
        self.customPlainLyrics = customPlainLyrics
        self.bilingualLyrics = bilingualLyrics
        self.updatedAt = updatedAt
    }
}
