import Foundation
import Observation

public protocol ScrobbleQueueStoring: Sendable {
    func loadPending() -> [ScrobbleRecord]
    func savePending(_ records: [ScrobbleRecord])
    func clear()
}

public protocol ScrobbleCursorStoring: Sendable {
    func loadLastRecentlyPlayedAfterMs() -> Int64?
    func saveLastRecentlyPlayedAfterMs(_ afterMs: Int64)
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

public final class FileScrobbleCursorStore: ScrobbleCursorStoring, @unchecked Sendable {
    private static let fileName = "scrobble-cursor.json"

    private struct CursorPayload: Codable {
        let lastRecentlyPlayedAfterMs: Int64
    }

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

    public func loadLastRecentlyPlayedAfterMs() -> Int64? {
        lock.withLock {
            guard let data = try? Data(contentsOf: fileURL),
                  let payload = try? JSONDecoder().decode(CursorPayload.self, from: data) else {
                return nil
            }
            return payload.lastRecentlyPlayedAfterMs
        }
    }

    public func saveLastRecentlyPlayedAfterMs(_ afterMs: Int64) {
        lock.withLock {
            guard let data = try? JSONEncoder().encode(CursorPayload(lastRecentlyPlayedAfterMs: afterMs)) else {
                return
            }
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

public final class InMemoryScrobbleCursorStore: ScrobbleCursorStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var afterMs: Int64?

    public init(initialAfterMs: Int64? = nil) {
        self.afterMs = initialAfterMs
    }

    public func loadLastRecentlyPlayedAfterMs() -> Int64? {
        lock.withLock { afterMs }
    }

    public func saveLastRecentlyPlayedAfterMs(_ afterMs: Int64) {
        lock.withLock { self.afterMs = afterMs }
    }

    public func clear() {
        lock.withLock { self.afterMs = nil }
    }
}

/// Observes `PlayerStore` playback updates and Spotify `recently-played` backfill.
///
/// Key guarantees:
/// - Validates elapsed listening time against actual `progress_ms` advancement so paused or stalled states
///   never inflate listening time.
/// - Emits an initial scrobble once the >= 30s or >= 50% threshold is met, then keeps updating the same
///   `idempotencyKey` with the full accumulated listening duration as playback continues, pauses,
///   suspends to background, or switches tracks.
/// - Ingests incremental Spotify `recently-played` history to capture plays that occurred while Neoify
///   was backgrounded, minimized, closed, or controlled from another device.
@MainActor
@Observable
public final class ScrobbleReporter {
    public struct ThresholdConfiguration: Sendable, Equatable {
        public let minAbsoluteSeconds: TimeInterval
        public let minDurationFraction: Double
        public let maxBatchSize: Int
        public let maxQueueSize: Int
        public let maxObservedDeltaSeconds: TimeInterval
        public let progressUpdateStepSeconds: TimeInterval
        public let retryFlushCooldownSeconds: TimeInterval

        public init(
            minAbsoluteSeconds: TimeInterval = 30,
            minDurationFraction: Double = 0.5,
            maxBatchSize: Int = 50,
            maxQueueSize: Int = 2_000,
            maxObservedDeltaSeconds: TimeInterval = 30,
            progressUpdateStepSeconds: TimeInterval = 30,
            retryFlushCooldownSeconds: TimeInterval = 30
        ) {
            self.minAbsoluteSeconds = minAbsoluteSeconds
            self.minDurationFraction = minDurationFraction
            self.maxBatchSize = maxBatchSize
            self.maxQueueSize = maxQueueSize
            self.maxObservedDeltaSeconds = maxObservedDeltaSeconds
            self.progressUpdateStepSeconds = progressUpdateStepSeconds
            self.retryFlushCooldownSeconds = retryFlushCooldownSeconds
        }
    }

    private struct ActiveSession {
        let idempotencyKey: String
        let track: SpotifyTrack
        let startedAt: Date
        var accumulatedListenedMs: Int
        var lastEnqueuedListenedMs: Int
        var lastObservedAt: Date
        var lastObservedProgressMs: Int
        var wasPlaying: Bool
        var wasSuspendedWhilePlaying: Bool
        var deviceName: String?
        var hasEnqueued: Bool
    }

    public private(set) var pendingCount: Int = 0
    public private(set) var isFlushing = false
    public private(set) var lastFlushedAt: Date?
    public private(set) var lastFlushError: String?
    public private(set) var lastHistoryBackfillAt: Date?
    public private(set) var lastHistoryBackfillCount: Int = 0
    public private(set) var needsRecentlyPlayedScope = false

    private var pendingQueue: [ScrobbleRecord] = []
    private var activeSession: ActiveSession?
    private var lastFlushAttemptAt: Date?

    private let scrobbleService: any ScrobbleServicing
    private let queueStore: any ScrobbleQueueStoring
    private let cursorStore: any ScrobbleCursorStoring
    private let isUploadAllowed: @MainActor () -> Bool
    private let clock: any NeoifyClock
    private let config: ThresholdConfiguration
    private let onScrobbleFlushed: (@MainActor () -> Void)?

    public init(
        scrobbleService: any ScrobbleServicing,
        queueStore: any ScrobbleQueueStoring = FileScrobbleQueueStore(),
        cursorStore: any ScrobbleCursorStoring = FileScrobbleCursorStore(),
        isUploadAllowed: @escaping @MainActor () -> Bool,
        clock: any NeoifyClock = SystemNeoifyClock(),
        config: ThresholdConfiguration = ThresholdConfiguration(),
        onScrobbleFlushed: (@MainActor () -> Void)? = nil
    ) {
        self.scrobbleService = scrobbleService
        self.queueStore = queueStore
        self.cursorStore = cursorStore
        self.isUploadAllowed = isUploadAllowed
        self.clock = clock
        self.config = config
        self.onScrobbleFlushed = onScrobbleFlushed

        let loaded = queueStore.loadPending()
        self.pendingQueue = loaded
        self.pendingCount = loaded.count
    }

    public var lastRecentlyPlayedAfterMs: Int64? {
        cursorStore.loadLastRecentlyPlayedAfterMs()
    }

    public func markNeedsRecentlyPlayedScope(_ needed: Bool) {
        needsRecentlyPlayedScope = needed
    }

    /// Feeds the latest observed Spotify playback state into the scrobble state machine.
    public func observePlayback(
        state: PlaybackState?,
        interpolatedProgressMs: Int? = nil
    ) {
        let now = clock.wallNow()

        guard let state, let track = state.item, !track.uri.isEmpty else {
            finalizeCurrentSessionIfEligible(at: now, forceFlush: true)
            activeSession = nil
            return
        }

        let currentProgressMs = max(0, interpolatedProgressMs ?? state.progressMs ?? 0)
        let deviceName = state.device?.name

        if var session = activeSession {
            if session.track.uri == track.uri {
                let durationMs = track.effectiveDurationMs
                let minRestartFromMs = durationMs > 0
                    ? min(max(20_000, Int(Double(durationMs) * 0.5)), max(20_000, durationMs - 10_000))
                    : 20_000
                let restarted = session.hasEnqueued
                    && session.lastObservedProgressMs >= minRestartFromMs
                    && currentProgressMs < 15_000

                if restarted {
                    finalizeCurrentSessionIfEligible(at: now, forceFlush: true)
                    activeSession = makeSession(
                        track: track,
                        progressMs: currentProgressMs,
                        isPlaying: state.isPlaying,
                        deviceName: deviceName,
                        now: now
                    )
                    return
                }

                if session.wasPlaying || session.wasSuspendedWhilePlaying {
                    let creditedMs = computeCreditedDeltaMs(
                        for: session,
                        currentProgressMs: currentProgressMs,
                        currentlyPlaying: state.isPlaying,
                        now: now
                    )
                    session.accumulatedListenedMs += creditedMs
                }

                let transitionedToPaused = session.wasPlaying && !state.isPlaying
                session.lastObservedAt = now
                session.lastObservedProgressMs = currentProgressMs
                session.wasPlaying = state.isPlaying
                session.wasSuspendedWhilePlaying = false
                if let deviceName, !deviceName.isEmpty {
                    session.deviceName = deviceName
                }

                activeSession = session
                evaluateAndPersistSession(at: now, forceUpdateIfEnqueued: transitionedToPaused)
                flushPendingIfDue(now: now)
                return
            } else {
                // Track changed: credit bounded remaining tail if the previous track was actively playing,
                // then persist its final accumulated duration before starting the next session.
                if session.wasPlaying && !session.wasSuspendedWhilePlaying {
                    let wallDeltaMs = max(0, Int(now.timeIntervalSince(session.lastObservedAt) * 1000))
                    let maxDeltaMs = Int(config.maxObservedDeltaSeconds * 1000)
                    let durationMs = session.track.effectiveDurationMs
                    let remainingTrackMs = durationMs > 0
                        ? max(0, durationMs - session.lastObservedProgressMs)
                        : maxDeltaMs

                    // Avoid falsely crediting a track that was barely started before a long background gap;
                    // completed background plays are recovered accurately via `recently-played`.
                    let isLongGapWithMinimalPlay = wallDeltaMs > maxDeltaMs * 2 && session.accumulatedListenedMs < 15_000
                    if !isLongGapWithMinimalPlay {
                        let tailCreditMs = min(wallDeltaMs, maxDeltaMs, remainingTrackMs)
                        session.accumulatedListenedMs += tailCreditMs
                    }
                    session.lastObservedAt = now
                    activeSession = session
                }
                finalizeCurrentSessionIfEligible(at: now, forceFlush: true)
            }
        }

        activeSession = makeSession(
            track: track,
            progressMs: currentProgressMs,
            isPlaying: state.isPlaying,
            deviceName: deviceName,
            now: now
        )

        flushPendingIfDue(now: now)
    }

    /// Called immediately before foreground polling is suspended (e.g. app backgrounded or macOS window inactive).
    /// Credits progress up to the suspension instant and persists any eligible duration update to disk.
    public func handlePlaybackSuspended(interpolatedProgressMs: Int? = nil) {
        let now = clock.wallNow()
        guard var session = activeSession else {
            if !pendingQueue.isEmpty && isUploadAllowed() {
                Task { await flushPending() }
            }
            return
        }

        if session.wasPlaying {
            let resolvedProgressMs = max(session.lastObservedProgressMs, interpolatedProgressMs ?? session.lastObservedProgressMs)
            let creditedMs = computeCreditedDeltaMs(
                for: session,
                currentProgressMs: resolvedProgressMs,
                currentlyPlaying: true,
                now: now
            )
            session.accumulatedListenedMs += creditedMs
            session.lastObservedAt = now
            session.lastObservedProgressMs = resolvedProgressMs
            session.wasSuspendedWhilePlaying = true
            activeSession = session
        }

        finalizeCurrentSessionIfEligible(at: now, forceFlush: true)
    }

    /// Ingests Spotify `GET /v1/me/player/recently-played` items to backfill plays missed while backgrounded,
    /// closed, or playing on other devices. Returns the number of newly enqueued history records.
    @discardableResult
    public func ingestRecentlyPlayed(_ response: SpotifyRecentlyPlayedResponse) -> Int {
        needsRecentlyPlayedScope = false
        let now = clock.wallNow()
        let previousAfterMs = cursorStore.loadLastRecentlyPlayedAfterMs()

        var maxObservedPlayedAtMs = previousAfterMs ?? 0
        if let cursorAfter = response.cursors?.after, let parsedCursor = Int64(cursorAfter) {
            maxObservedPlayedAtMs = max(maxObservedPlayedAtMs, parsedCursor)
        }

        let parsedItems: [(item: SpotifyPlayHistoryItem, playedAt: Date, playedAtMs: Int64)] = response.items.compactMap { item in
            guard !item.track.uri.isEmpty,
                  let playedAt = Self.parseISO8601Date(item.playedAt) else {
                return nil
            }
            let playedAtMs = Int64((playedAt.timeIntervalSince1970 * 1000).rounded())
            return (item, playedAt, playedAtMs)
        }
        .sorted { $0.playedAtMs < $1.playedAtMs }

        var newlyEnqueued = 0
        for entry in parsedItems {
            if entry.playedAtMs > maxObservedPlayedAtMs {
                maxObservedPlayedAtMs = entry.playedAtMs
            }
            if let previousAfterMs, entry.playedAtMs <= previousAfterMs {
                continue
            }

            let track = entry.item.track
            let durationMs = max(0, track.effectiveDurationMs)
            // Spotify only records tracks in `recently-played` once played past ~30s and completed/skipped.
            let listenedMs = durationMs > 0 ? max(1_000, durationMs) : 30_000
            let startedAt = entry.playedAt.addingTimeInterval(-TimeInterval(listenedMs) / 1000)
            let key = "rp:\(track.uri)#\(Int(entry.playedAt.timeIntervalSince1970))"

            let record = ScrobbleRecord(
                idempotencyKey: key,
                trackUri: track.uri,
                trackName: track.name,
                artistName: track.artistNames,
                artistId: track.artists?.first?.id,
                albumName: track.album?.name,
                albumId: track.album?.id,
                artworkUrl: track.artworkURL?.absoluteString,
                durationMs: durationMs,
                listenedMs: listenedMs,
                startedAt: startedAt,
                playedAt: entry.playedAt,
                deviceName: nil
            )

            if upsertIntoPendingQueue(record, triggerFlush: false) {
                newlyEnqueued += 1
            }
        }

        if maxObservedPlayedAtMs > (previousAfterMs ?? 0) {
            cursorStore.saveLastRecentlyPlayedAfterMs(maxObservedPlayedAtMs)
        }

        lastHistoryBackfillAt = now
        lastHistoryBackfillCount = newlyEnqueued

        if newlyEnqueued > 0 && isUploadAllowed() {
            Task { await flushPending() }
        }
        return newlyEnqueued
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
        lastFlushAttemptAt = clock.wallNow()
        defer { isFlushing = false }

        var totalUploaded = 0

        while !pendingQueue.isEmpty && isUploadAllowed() {
            let batch = Array(pendingQueue.prefix(config.maxBatchSize))
            do {
                _ = try await scrobbleService.uploadBatch(batch)
                let uploadedSnapshot = Dictionary(uniqueKeysWithValues: batch.map { ($0.idempotencyKey, $0.listenedMs) })
                pendingQueue.removeAll { record in
                    guard let sentMs = uploadedSnapshot[record.idempotencyKey] else { return false }
                    // Keep record if a newer, longer duration update arrived while this batch was in flight.
                    return record.listenedMs <= sentMs
                }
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

    public func resetHistoryCursor() {
        cursorStore.clear()
        lastHistoryBackfillAt = nil
        lastHistoryBackfillCount = 0
    }

    private func flushPendingIfDue(now: Date) {
        guard !pendingQueue.isEmpty, isUploadAllowed(), !isFlushing else { return }
        if let lastAttempt = lastFlushAttemptAt,
           now.timeIntervalSince(lastAttempt) < config.retryFlushCooldownSeconds {
            return
        }
        Task { await flushPending() }
    }

    private func computeCreditedDeltaMs(
        for session: ActiveSession,
        currentProgressMs: Int,
        currentlyPlaying: Bool,
        now: Date
    ) -> Int {
        let wallDeltaMs = max(0, Int(now.timeIntervalSince(session.lastObservedAt) * 1000))
        guard wallDeltaMs > 0 else { return 0 }

        let progressDeltaMs = currentProgressMs - session.lastObservedProgressMs
        let maxForegroundDeltaMs = Int(config.maxObservedDeltaSeconds * 1000)
        let effectiveWallCapMs: Int
        if session.wasSuspendedWhilePlaying {
            let trackDurationCap = session.track.effectiveDurationMs > 0
                ? session.track.effectiveDurationMs
                : maxForegroundDeltaMs
            effectiveWallCapMs = min(wallDeltaMs, trackDurationCap)
        } else {
            effectiveWallCapMs = min(wallDeltaMs, maxForegroundDeltaMs)
        }

        if progressDeltaMs > 0 {
            // Normal playback or post-background resume where progress advanced continuously.
            // Allow 2.5s slack for Spotify Connect reporting jitter; cap seek jumps to actual wall time.
            if progressDeltaMs <= effectiveWallCapMs + 2_500 {
                return min(effectiveWallCapMs, progressDeltaMs + 1_500)
            } else {
                // Forward seek detected: credit at most the elapsed foreground wall time.
                return min(wallDeltaMs, maxForegroundDeltaMs)
            }
        } else if progressDeltaMs == 0 {
            // Progress did not move at all (e.g. paused externally or stalled) -> do not inflate duration.
            return 0
        } else {
            // Backward seek within the same track: credit only a short foreground slice if still actively playing.
            guard currentlyPlaying && !session.wasSuspendedWhilePlaying else { return 0 }
            return min(wallDeltaMs, min(maxForegroundDeltaMs, 6_000))
        }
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
        let key = ScrobbleRecord.makeIdempotencyKey(
            trackURI: track.uri,
            startedAt: estimatedStart
        )
        return ActiveSession(
            idempotencyKey: key,
            track: track,
            startedAt: estimatedStart,
            accumulatedListenedMs: 0,
            lastEnqueuedListenedMs: 0,
            lastObservedAt: now,
            lastObservedProgressMs: progressMs,
            wasPlaying: isPlaying,
            wasSuspendedWhilePlaying: false,
            deviceName: deviceName,
            hasEnqueued: false
        )
    }

    private func evaluateAndPersistSession(at now: Date, forceUpdateIfEnqueued: Bool) {
        guard var session = activeSession else { return }
        guard meetsThreshold(listenedMs: session.accumulatedListenedMs, durationMs: session.track.effectiveDurationMs) else {
            return
        }

        let record = buildRecord(from: session, playedAt: now)
        let stepMs = Int(config.progressUpdateStepSeconds * 1000)

        if !session.hasEnqueued {
            session.hasEnqueued = true
            session.lastEnqueuedListenedMs = record.listenedMs
            activeSession = session
            _ = upsertIntoPendingQueue(record, triggerFlush: true)
            return
        }

        let deltaSinceLastEnqueue = record.listenedMs - session.lastEnqueuedListenedMs
        guard deltaSinceLastEnqueue > 0 else { return }

        if forceUpdateIfEnqueued || deltaSinceLastEnqueue >= stepMs {
            session.lastEnqueuedListenedMs = record.listenedMs
            activeSession = session
            _ = upsertIntoPendingQueue(record, triggerFlush: forceUpdateIfEnqueued)
        }
    }

    private func finalizeCurrentSessionIfEligible(at now: Date, forceFlush: Bool) {
        evaluateAndPersistSession(at: now, forceUpdateIfEnqueued: true)
        if forceFlush && !pendingQueue.isEmpty && isUploadAllowed() {
            Task { await flushPending() }
        }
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
            idempotencyKey: session.idempotencyKey,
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

    @discardableResult
    private func upsertIntoPendingQueue(_ record: ScrobbleRecord, triggerFlush: Bool) -> Bool {
        if let existingIndex = pendingQueue.firstIndex(where: { $0.idempotencyKey == record.idempotencyKey }) {
            let existing = pendingQueue[existingIndex]
            if record.listenedMs > existing.listenedMs || record.playedAt > existing.playedAt {
                pendingQueue[existingIndex] = record
                queueStore.savePending(pendingQueue)
                if triggerFlush && isUploadAllowed() {
                    Task { await flushPending() }
                }
                return true
            }
            return false
        }

        pendingQueue.append(record)
        if pendingQueue.count > config.maxQueueSize {
            pendingQueue.removeFirst(pendingQueue.count - config.maxQueueSize)
        }
        pendingCount = pendingQueue.count
        queueStore.savePending(pendingQueue)

        if triggerFlush && isUploadAllowed() {
            Task { await flushPending() }
        }
        return true
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }
}
