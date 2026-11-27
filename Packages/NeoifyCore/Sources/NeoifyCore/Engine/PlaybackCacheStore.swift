import Foundation

/// Persisted snapshot of the most recent known Spotify playback session so the player UI
/// can open directly onto the last played track even when no Connect device is currently active.
public struct CachedPlaybackSession: Codable, Sendable, Equatable {
    public let playbackState: PlaybackState
    public let isCurrentTrackSaved: Bool?
    public let queue: PlaybackQueue?
    public let cachedAt: Date

    public init(
        playbackState: PlaybackState,
        isCurrentTrackSaved: Bool? = nil,
        queue: PlaybackQueue? = nil,
        cachedAt: Date = Date()
    ) {
        self.playbackState = playbackState
        self.isCurrentTrackSaved = isCurrentTrackSaved
        self.queue = queue
        self.cachedAt = cachedAt
    }
}

public protocol PlaybackCacheStoring: Sendable {
    func load() -> CachedPlaybackSession?
    func save(_ session: CachedPlaybackSession)
    func clear()
}

/// Atomic disk-backed cache stored inside Application Support (falls back to Caches if unavailable).
public final class FilePlaybackCacheStore: PlaybackCacheStoring, @unchecked Sendable {
    private static let fileName = "last-playback-state.json"

    private let lock = NSLock()
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = baseDir
                .appendingPathComponent("Neoify", isDirectory: true)
                .appendingPathComponent(Self.fileName)
        }
    }

    public func load() -> CachedPlaybackSession? {
        lock.withLock {
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(CachedPlaybackSession.self, from: data)
        }
    }

    public func save(_ session: CachedPlaybackSession) {
        lock.withLock {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(session) else { return }

            let directory = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    public func clear() {
        lock.withLock {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}

public final class InMemoryPlaybackCacheStore: PlaybackCacheStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storedSession: CachedPlaybackSession?

    public init(initialSession: CachedPlaybackSession? = nil) {
        self.storedSession = initialSession
    }

    public func load() -> CachedPlaybackSession? {
        lock.withLock { storedSession }
    }

    public func save(_ session: CachedPlaybackSession) {
        lock.withLock { storedSession = session }
    }

    public func clear() {
        lock.withLock { storedSession = nil }
    }
}
