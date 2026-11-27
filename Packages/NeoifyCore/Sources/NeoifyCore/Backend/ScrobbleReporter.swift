import Foundation
import Observation

public protocol ScrobbleQueueStoring: Sendable {
    func loadPending() -> [ScrobbleRecord]
    func savePending(_ records: [ScrobbleRecord])
    func clear()
}

public final class FileScrobbleQueueStore: ScrobbleQueueStoring, @unchecked Sendable {
    private static let fileName = "scrobble-queue.json"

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

    public func loadPending() -> [ScrobbleRecord] {
        lock.withLock {
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            return (try? BackendJSONCoding.makeDecoder().decode([ScrobbleRecord].self, from: data)) ?? []
        }
    }

    public func savePending(_ records: [ScrobbleRecord]) {
        lock.withLock {
            guard let data = try? BackendJSONCoding.makeEncoder().encode(records) else { return }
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

public final class InMemoryScrobbleQueueStore: ScrobbleQueueStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [ScrobbleRecord]

    public init(initialRecords: [ScrobbleRecord] = []) {
        self.records = initialRecords
    }

    public func loadPending() -> [ScrobbleRecord] {
        lock.withLock { records }
    }

    public func savePending(_ records: [ScrobbleRecord]) {
        lock.withLock { self.records = records }
    }

    public func clear() {
        lock.withLock { self.records = [] }
    }
}

/// Observes `PlayerStore` playback updates with zero extra Spotify API requests.
/// Once continuous playback of a track reaches >= 30s or >= 50% of its duration,
/// enqueues an idempotent scrobble record into an offline persistent queue and flushes in batches.
@MainActor
@Observable
public final class ScrobbleReporter {
    public struct ThresholdConfiguration: Sendable, Equatable {
        public let minAbsoluteSeconds: TimeInterval
        public let minDurationFraction: Double
        public let maxBatchSize: Int
        public let maxQueueSize: Int
        public let maxObservedDeltaSeconds: TimeInterval

        public init(
            minAbsoluteSeconds: TimeInterval = 30,
            minDurationFraction: Double = 0.5,
            maxBatchSize: Int = 50,
            maxQueueSize: Int = 2_000,
            maxObservedDeltaSeconds: TimeInterval = 30
        ) {
            self.minAbsoluteSeconds = minAbsoluteSeconds
            self.minDurationFraction = minDurationFraction
            self.maxBatchSize = maxBatchSize
            self.maxQueueSize = maxQueueSize
            self.maxObservedDeltaSeconds = maxObservedDeltaSeconds
        }
    }

    private struct ActiveSession {
        let track: SpotifyTrack
        let startedAt: Date
        var accumulatedListenedMs: Int
        var lastObservedAt: Date
        var lastObservedProgressMs: Int
        var wasPlaying: Bool
        var deviceName: String?
        var hasEnqueued: Bool
    }

    public private(set) var pendingCount: Int = 0
    public private(set) var isFlushing = false
    public private(set) var lastFlushedAt: Date?
    public private(set) var lastFlushError: String?

    private var pendingQueue: [ScrobbleRecord] = []
    private var activeSession: ActiveSession?

    private let scrobbleService: any ScrobbleServicing
    private let queueStore: any ScrobbleQueueStoring
    private let isUploadAllowed: @MainActor () -> Bool
    private let clock: any NeoifyClock
    private let config: ThresholdConfiguration
    private let onScrobbleFlushed: (@MainActor () -> Void)?

    public init(
        scrobbleService: any ScrobbleServicing,
        queueStore: any ScrobbleQueueStoring = FileScrobbleQueueStore(),
        isUploadAllowed: @escaping @MainActor () -> Bool,
        clock: any NeoifyClock = SystemNeoifyClock(),
        config: ThresholdConfiguration = ThresholdConfiguration(),
        onScrobbleFlushed: (@MainActor () -> Void)? = nil
    ) {
        self.scrobbleService = scrobbleService
        self.queueStore = queueStore
        self.isUploadAllowed = isUploadAllowed
        self.clock = clock
        self.config = config
        self.onScrobbleFlushed = onScrobbleFlushed

        let loaded = queueStore.loadPending()
        self.pendingQueue = loaded
        self.pendingCount = loaded.count
    }

    /// Feeds the latest observed Spotify playback state into the scrobble state machine.
    public func observePlayback(
        state: PlaybackState?,
        interpolatedProgressMs: Int? = nil
    ) {
        let now = clock.wallNow()

        guard let state, let track = state.item, !track.uri.isEmpty else {
            finalizeCurrentSessionIfEligible(at: now)
            activeSession = nil
            return
        }

        let currentProgressMs = max(0, interpolatedProgressMs ?? state.progressMs ?? 0)
        let deviceName = state.device?.name

        if var session = activeSession {
            if session.track.uri == track.uri {
                // Detect track repeat/restart from the beginning after a substantial play.
                let restarted = session.hasEnqueued
                    && session.lastObservedProgressMs > 20_000
                    && currentProgressMs < 15_000

                if restarted {
                    activeSession = makeSession(
                        track: track,
                        progressMs: currentProgressMs,
                        isPlaying: state.isPlaying,
                        deviceName: deviceName,
                        now: now
                    )
                    return
                }

                if session.wasPlaying {
                    let wallDeltaSec = max(0, now.timeIntervalSince(session.lastObservedAt))
                    let boundedDeltaSec = min(wallDeltaSec, config.maxObservedDeltaSeconds)
                    session.accumulatedListenedMs += Int(boundedDeltaSec * 1000)
                }

                session.lastObservedAt = now
                session.lastObservedProgressMs = currentProgressMs
                session.wasPlaying = state.isPlaying
                if let deviceName, !deviceName.isEmpty {
                    session.deviceName = deviceName
                }

                activeSession = session
                evaluateThresholdAndEnqueue(at: now)
                return
            } else {
                // Track changed: credit bounded time up to now if it was playing, then finalize.
                if session.wasPlaying {
                    let wallDeltaSec = max(0, now.timeIntervalSince(session.lastObservedAt))
                    let boundedDeltaSec = min(wallDeltaSec, config.maxObservedDeltaSeconds)
                    session.accumulatedListenedMs += Int(boundedDeltaSec * 1000)
                    session.lastObservedAt = now
                    activeSession = session
                }
                finalizeCurrentSessionIfEligible(at: now)
            }
        }

        activeSession = makeSession(
            track: track,
            progressMs: currentProgressMs,
            isPlaying: state.isPlaying,
            deviceName: deviceName,
            now: now
        )

        if !pendingQueue.isEmpty && isUploadAllowed() {
            Task { await flushPending() }
        }
    }

    public func resetActiveSession() {
        activeSession = nil
    }

    @discardableResult
    public func flushPending() async -> Int {
        guard !isFlushing else { return 0 }
        guard !pendingQueue.isEmpty else { return 0 }
        guard isUploadAllowed() else { return 0 }

        isFlushing = true
        defer { isFlushing = false }

        var totalUploaded = 0

        while !pendingQueue.isEmpty && isUploadAllowed() {
            let batch = Array(pendingQueue.prefix(config.maxBatchSize))
            do {
                _ = try await scrobbleService.uploadBatch(batch)
                let uploadedKeys = Set(batch.map(\.idempotencyKey))
                pendingQueue.removeAll { uploadedKeys.contains($0.idempotencyKey) }
                pendingCount = pendingQueue.count
                queueStore.savePending(pendingQueue)
                lastFlushedAt = clock.wallNow()
                lastFlushError = nil
                totalUploaded += batch.count
            } catch {
                lastFlushError = error.localizedDescription
                break
            }
        }

        if totalUploaded > 0 {
            onScrobbleFlushed?()
        }
        return totalUploaded
    }

    public func clearAllPending() {
        pendingQueue = []
        pendingCount = 0
        queueStore.clear()
    }

    private func makeSession(
        track: SpotifyTrack,
        progressMs: Int,
        isPlaying: Bool,
        deviceName: String?,
        now: Date
    ) -> ActiveSession {
        let estimatedStart = progressMs > 0
            ? now.addingTimeInterval(-TimeInterval(min(progressMs, track.effectiveDurationMs > 0 ? track.effectiveDurationMs : progressMs)) / 1000)
            : now
        return ActiveSession(
            track: track,
            startedAt: estimatedStart,
            accumulatedListenedMs: 0,
            lastObservedAt: now,
            lastObservedProgressMs: progressMs,
            wasPlaying: isPlaying,
            deviceName: deviceName,
            hasEnqueued: false
        )
    }

    private func evaluateThresholdAndEnqueue(at now: Date) {
        guard var session = activeSession, !session.hasEnqueued else { return }
        guard meetsThreshold(listenedMs: session.accumulatedListenedMs, durationMs: session.track.effectiveDurationMs) else {
            return
        }

        let record = buildRecord(from: session, playedAt: now)
        session.hasEnqueued = true
        activeSession = session
        enqueue(record)
    }

    private func finalizeCurrentSessionIfEligible(at now: Date) {
        evaluateThresholdAndEnqueue(at: now)
    }

    private func meetsThreshold(listenedMs: Int, durationMs: Int) -> Bool {
        guard listenedMs >= 1_000 else { return false }
        let absoluteThresholdMs = Int(config.minAbsoluteSeconds * 1000)
        if listenedMs >= absoluteThresholdMs {
            return true
        }
        if durationMs > 0 {
            let fractionThresholdMs = Int(Double(durationMs) * config.minDurationFraction)
            return listenedMs >= max(1_000, fractionThresholdMs)
        }
        return false
    }

    private func buildRecord(from session: ActiveSession, playedAt: Date) -> ScrobbleRecord {
        let track = session.track
        let durationMs = max(0, track.effectiveDurationMs)
        let boundedListenedMs = durationMs > 0
            ? min(max(1_000, session.accumulatedListenedMs), durationMs)
            : max(1_000, session.accumulatedListenedMs)

        return ScrobbleRecord(
            idempotencyKey: ScrobbleRecord.makeIdempotencyKey(
                trackURI: track.uri,
                startedAt: session.startedAt
            ),
            trackUri: track.uri,
            trackName: track.name,
            artistName: track.artistNames,
            artistId: track.artists?.first?.id,
            albumName: track.album?.name,
            albumId: track.album?.id,
            artworkUrl: track.artworkURL?.absoluteString,
            durationMs: durationMs,
            listenedMs: boundedListenedMs,
            startedAt: session.startedAt,
            playedAt: playedAt,
            deviceName: session.deviceName
        )
    }

    private func enqueue(_ record: ScrobbleRecord) {
        if pendingQueue.contains(where: { $0.idempotencyKey == record.idempotencyKey }) {
            return
        }
        pendingQueue.append(record)
        if pendingQueue.count > config.maxQueueSize {
            pendingQueue.removeFirst(pendingQueue.count - config.maxQueueSize)
        }
        pendingCount = pendingQueue.count
        queueStore.savePending(pendingQueue)

        if isUploadAllowed() {
            Task { await flushPending() }
        }
    }
}
