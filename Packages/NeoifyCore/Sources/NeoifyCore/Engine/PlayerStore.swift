import Foundation
import Observation

@MainActor
@Observable
public final class PlayerStore {
    public struct TimingConfiguration: Sendable, Equatable {
        public let playingPollInterval: Duration
        public let pausedPollInterval: Duration
        public let trackEndBuffer: Duration
        public let controlDebounce: Duration
        public let reconciliationDelay: Duration

        public init(
            playingPollInterval: Duration = .seconds(6),
            pausedPollInterval: Duration = .seconds(25),
            trackEndBuffer: Duration = .milliseconds(500),
            controlDebounce: Duration = .milliseconds(300),
            reconciliationDelay: Duration = .milliseconds(500)
        ) {
            self.playingPollInterval = playingPollInterval
            self.pausedPollInterval = pausedPollInterval
            self.trackEndBuffer = trackEndBuffer
            self.controlDebounce = controlDebounce
            self.reconciliationDelay = reconciliationDelay
        }
    }

    public private(set) var playbackState: PlaybackState?
    public private(set) var devices: [PlaybackDevice] = []
    public private(set) var queue: PlaybackQueue?
    public private(set) var isCurrentTrackSaved: Bool?
    public private(set) var isLoadingState = false
    public private(set) var isForegroundActive = false
    public private(set) var isNoActiveDevice = false
    public private(set) var rateLimitCooldownUntil: Date?
    public private(set) var rateLimitReason: String?
    public private(set) var lastSyncedAt: Date?
    public private(set) var lastErrorMessage: String?
    public private(set) var currentPollingIntervalSeconds: TimeInterval = 6

    // Local monotonic anchor for smooth progress interpolation (zero extra API polling)
    private var anchorProgressMs: Int = 0
    private var anchorInstant: ContinuousClock.Instant
    private var isAnchorPlaying = false
    private var scrubbingProgressMs: Int?

    private let playerService: any PlayerServicing
    private let libraryService: any LibraryServicing
    private let clock: any NeoifyClock
    private let timing: TimingConfiguration
    private let widgetSnapshotStore: (any WidgetSnapshotStoring)?
    private let httpClient: (any HTTPClientProtocol)?
    private let onWidgetSnapshotChanged: (@Sendable () -> Void)?

    private var pollingTask: Task<Void, Never>?
    private var seekDebounceTask: Task<Void, Never>?
    private var volumeDebounceTask: Task<Void, Never>?
    private var reconciliationTask: Task<Void, Never>?
    private var artworkCacheTask: Task<Void, Never>?
    private var lastPublishedSnapshot: WidgetPlaybackSnapshot?

    public init(
        playerService: any PlayerServicing,
        libraryService: any LibraryServicing,
        clock: any NeoifyClock = SystemNeoifyClock(),
        timing: TimingConfiguration = TimingConfiguration(),
        widgetSnapshotStore: (any WidgetSnapshotStoring)? = nil,
        httpClient: (any HTTPClientProtocol)? = nil,
        onWidgetSnapshotChanged: (@Sendable () -> Void)? = nil
    ) {
        self.playerService = playerService
        self.libraryService = libraryService
        self.clock = clock
        self.timing = timing
        self.widgetSnapshotStore = widgetSnapshotStore
        self.httpClient = httpClient
        self.onWidgetSnapshotChanged = onWidgetSnapshotChanged
        self.anchorInstant = clock.monotonicNow()
    }

    public var currentTrack: SpotifyTrack? {
        playbackState?.item
    }

    public var activeDevice: PlaybackDevice? {
        playbackState?.device ?? devices.first(where: \.isActive)
    }

    public var isPlaying: Bool {
        playbackState?.isPlaying ?? false
    }

    public var shuffleEnabled: Bool {
        playbackState?.shuffleState ?? false
    }

    public var repeatMode: RepeatMode {
        playbackState?.repeatState ?? .off
    }

    public var volumePercent: Int {
        playbackState?.device?.volumePercent ?? activeDevice?.volumePercent ?? 50
    }

    public var canAdjustVolume: Bool {
        playbackState?.device?.canAdjustVolume ?? activeDevice?.canAdjustVolume ?? false
    }

    public var durationMs: Int {
        playbackState?.item?.effectiveDurationMs ?? 0
    }

    public var isRateLimited: Bool {
        guard let cooldownUntil = rateLimitCooldownUntil else { return false }
        return cooldownUntil > clock.wallNow()
    }

    public var rateLimitRemainingSeconds: Int {
        guard let cooldownUntil = rateLimitCooldownUntil else { return 0 }
        return max(0, Int(ceil(cooldownUntil.timeIntervalSince(clock.wallNow()))))
    }

    public func interpolatedProgressMs(at instant: ContinuousClock.Instant? = nil) -> Int {
        if let scrubbingProgressMs {
            return clampProgress(scrubbingProgressMs)
        }
        guard isAnchorPlaying else {
            return clampProgress(anchorProgressMs)
        }
        let now = instant ?? clock.monotonicNow()
        let elapsed = anchorInstant.duration(to: now).millisecondsInt
        return clampProgress(anchorProgressMs + max(0, elapsed))
    }

    public func setForegroundActive(_ active: Bool) {
        guard isForegroundActive != active else { return }
        isForegroundActive = active

        if active {
            startPollingLoop()
        } else {
            pollingTask?.cancel()
            pollingTask = nil
        }
    }

    public func refreshPlaybackState(includeQueue: Bool = false) async {
        if isRateLimited {
            return
        }

        isLoadingState = true
        defer { isLoadingState = false }

        do {
            let previousTrackURI = playbackState?.item?.uri
            let state = try await playerService.fetchPlaybackState()
            clearRateLimitIfExpired()
            lastErrorMessage = nil
            lastSyncedAt = clock.wallNow()

            if let state {
                isNoActiveDevice = false
                applyServerPlaybackState(state)

                let newURI = state.item?.uri
                let trackChanged = newURI != previousTrackURI
                if trackChanged || isCurrentTrackSaved == nil {
                    await syncCurrentTrackSavedStatus(uri: newURI)
                }
                if includeQueue || trackChanged {
                    await refreshQueue()
                }
                publishWidgetSnapshot(isAuthenticated: true)
            } else {
                // HTTP 204 No Content: no active Connect playback session.
                playbackState = nil
                isCurrentTrackSaved = nil
                isNoActiveDevice = true
                updateAnchor(progressMs: 0, isPlaying: false)
                await refreshDevices()
                publishWidgetSnapshot(isAuthenticated: true)
            }
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func refreshDevices() async {
        guard !isRateLimited else { return }
        do {
            let fetched = try await playerService.fetchAvailableDevices()
            devices = fetched
            clearRateLimitIfExpired()
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: false)
        }
    }

    public func refreshQueue() async {
        guard !isRateLimited else { return }
        do {
            queue = try await playerService.fetchQueue()
            clearRateLimitIfExpired()
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: false)
        }
    }

    // MARK: - Optimistic Playback Controls

    public func togglePlayPause() async {
        guard let snapshot = playbackState else {
            await playDefaultOrFirstDevice()
            return
        }

        let targetPlaying = !snapshot.isPlaying
        let currentPos = interpolatedProgressMs()

        // Optimistic update
        playbackState?.isPlaying = targetPlaying
        playbackState?.progressMs = currentPos
        updateAnchor(progressMs: currentPos, isPlaying: targetPlaying)
        publishWidgetSnapshot(isAuthenticated: true, forceReload: true)

        do {
            if targetPlaying {
                try await playerService.play(
                    deviceID: snapshot.device?.id,
                    contextURI: nil,
                    uris: nil,
                    offsetURI: nil,
                    offsetPosition: nil,
                    positionMs: nil
                )
            } else {
                try await playerService.pause(deviceID: snapshot.device?.id)
            }
            lastErrorMessage = nil
            scheduleReconciliation()
        } catch {
            // Rollback on failure
            applyServerPlaybackState(snapshot)
            publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func skipToNext() async {
        let deviceID = activeDevice?.id
        do {
            try await playerService.skipToNext(deviceID: deviceID)
            updateAnchor(progressMs: 0, isPlaying: true)
            lastErrorMessage = nil
            scheduleReconciliation(includeQueue: true)
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func skipToPrevious() async {
        let deviceID = activeDevice?.id
        do {
            try await playerService.skipToPrevious(deviceID: deviceID)
            updateAnchor(progressMs: 0, isPlaying: true)
            lastErrorMessage = nil
            scheduleReconciliation(includeQueue: true)
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func toggleShuffle() async {
        guard let snapshot = playbackState else { return }
        let targetState = !(snapshot.shuffleState ?? false)
        playbackState?.shuffleState = targetState

        do {
            try await playerService.setShuffle(targetState, deviceID: snapshot.device?.id)
            lastErrorMessage = nil
            scheduleReconciliation()
        } catch {
            applyServerPlaybackState(snapshot)
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func cycleRepeatMode() async {
        guard let snapshot = playbackState else { return }
        let targetMode = (snapshot.repeatState ?? .off).nextMode
        playbackState?.repeatState = targetMode

        do {
            try await playerService.setRepeatMode(targetMode, deviceID: snapshot.device?.id)
            lastErrorMessage = nil
            scheduleReconciliation()
        } catch {
            applyServerPlaybackState(snapshot)
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    // MARK: - Debounced Seek & Volume

    public func beginScrubbing(progressMs: Int) {
        scrubbingProgressMs = clampProgress(progressMs)
    }

    public func updateScrubbing(progressMs: Int) {
        scrubbingProgressMs = clampProgress(progressMs)
    }

    public func commitSeek(progressMs: Int) {
        let clamped = clampProgress(progressMs)
        scrubbingProgressMs = nil
        scheduleDebouncedSeek(progressMs: clamped)
    }

    public func scheduleDebouncedSeek(progressMs: Int) {
        let clamped = clampProgress(progressMs)
        let rollbackState = playbackState
        let wasPlaying = isAnchorPlaying

        playbackState?.progressMs = clamped
        updateAnchor(progressMs: clamped, isPlaying: wasPlaying)

        seekDebounceTask?.cancel()
        seekDebounceTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await clock.sleep(for: timing.controlDebounce)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            do {
                try await playerService.seek(positionMs: clamped, deviceID: activeDevice?.id)
                lastErrorMessage = nil
                scheduleReconciliation()
            } catch {
                if let rollbackState {
                    applyServerPlaybackState(rollbackState)
                }
                await handleError(error, triggerDeviceFallbackIfNeeded: true)
            }
        }
    }

    public func setVolumeDebounced(_ percent: Int) {
        let clamped = max(0, min(100, percent))
        let rollbackState = playbackState
        let deviceID = activeDevice?.id

        playbackState?.device?.volumePercent = clamped
        if let idx = devices.firstIndex(where: { $0.id == deviceID }) {
            devices[idx].volumePercent = clamped
        }

        volumeDebounceTask?.cancel()
        volumeDebounceTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await clock.sleep(for: timing.controlDebounce)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            do {
                try await playerService.setVolume(percent: clamped, deviceID: deviceID)
                lastErrorMessage = nil
                scheduleReconciliation()
            } catch {
                if let rollbackState {
                    applyServerPlaybackState(rollbackState)
                }
                await handleError(error, triggerDeviceFallbackIfNeeded: true)
            }
        }
    }

    // MARK: - Context Play, Devices, Queue & Favorites

    public func playContext(
        contextURI: String,
        offsetURI: String? = nil,
        offsetPosition: Int? = nil,
        preferredDeviceID: String? = nil
    ) async {
        let targetDeviceID = preferredDeviceID ?? activeDevice?.id ?? devices.first?.id
        do {
            try await playerService.play(
                deviceID: targetDeviceID,
                contextURI: contextURI,
                uris: nil,
                offsetURI: offsetURI,
                offsetPosition: offsetPosition,
                positionMs: nil
            )
            isNoActiveDevice = false
            lastErrorMessage = nil
            scheduleReconciliation(includeQueue: true)
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func playTracks(
        uris: [String],
        offsetURI: String? = nil,
        preferredDeviceID: String? = nil
    ) async {
        let validURIs = uris.filter { !$0.isEmpty }
        guard !validURIs.isEmpty else { return }

        // Keep request payload bounded for Spotify Web API while starting cleanly at the requested track.
        let batchURIs: [String]
        let resolvedOffsetURI: String?
        if let offsetURI, let startIndex = validURIs.firstIndex(of: offsetURI) {
            let endIndex = min(startIndex + 50, validURIs.count)
            batchURIs = Array(validURIs[startIndex ..< endIndex])
            resolvedOffsetURI = nil
        } else {
            batchURIs = Array(validURIs.prefix(50))
            resolvedOffsetURI = offsetURI
        }

        let targetDeviceID = preferredDeviceID ?? activeDevice?.id ?? devices.first?.id
        do {
            try await playerService.play(
                deviceID: targetDeviceID,
                contextURI: nil,
                uris: batchURIs,
                offsetURI: resolvedOffsetURI,
                offsetPosition: nil,
                positionMs: nil
            )
            isNoActiveDevice = false
            lastErrorMessage = nil
            scheduleReconciliation(includeQueue: true)
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    public func transferPlayback(to device: PlaybackDevice, play: Bool = true) async {
        guard let deviceID = device.id, !deviceID.isEmpty else { return }
        do {
            try await playerService.transferPlayback(deviceID: deviceID, play: play)
            isNoActiveDevice = false
            lastErrorMessage = nil
            scheduleReconciliation(includeQueue: true)
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
        }
    }

    @discardableResult
    public func addTrackToQueue(uri: String) async -> Bool {
        do {
            try await playerService.addToQueue(uri: uri, deviceID: activeDevice?.id)
            lastErrorMessage = nil
            await refreshQueue()
            return true
        } catch {
            await handleError(error, triggerDeviceFallbackIfNeeded: true)
            return false
        }
    }

    public func toggleCurrentTrackFavorite() async {
        guard let uri = currentTrack?.uri else { return }
        let previousValue = isCurrentTrackSaved ?? false
        let nextValue = !previousValue
        isCurrentTrackSaved = nextValue
        publishWidgetSnapshot(isAuthenticated: true, forceReload: true)

        do {
            if nextValue {
                try await libraryService.save(uris: [uri])
            } else {
                try await libraryService.remove(uris: [uri])
            }
            lastErrorMessage = nil
        } catch {
            isCurrentTrackSaved = previousValue
            publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
            await handleError(error, triggerDeviceFallbackIfNeeded: false)
        }
    }

    public func syncSavedStateFromExternalToggle(uri: String, isSaved: Bool) {
        if currentTrack?.uri == uri {
            isCurrentTrackSaved = isSaved
            publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
        }
    }

    public func publishWidgetSnapshot(isAuthenticated: Bool = true, forceReload: Bool = false) {
        guard let widgetSnapshotStore else { return }

        let now = clock.wallNow()
        let snapshot = WidgetPlaybackSnapshot.from(
            playbackState: playbackState,
            queue: queue,
            isAuthenticated: isAuthenticated,
            isCurrentTrackSaved: isCurrentTrackSaved,
            isNoActiveDevice: isNoActiveDevice,
            rateLimitCooldownUntil: rateLimitCooldownUntil,
            activeDevice: activeDevice,
            progressMs: interpolatedProgressMs(),
            now: now
        )
        widgetSnapshotStore.saveSnapshot(snapshot)

        let shouldReload = forceReload || Self.requiresTimelineReload(previous: lastPublishedSnapshot, next: snapshot)
        lastPublishedSnapshot = snapshot

        let currentArtURL = snapshot.artworkURLString
        let nextArtURL = snapshot.upcomingTracks.first?.artworkURLString
        let needsCurrentArtwork = currentArtURL.map { !$0.isEmpty && widgetSnapshotStore.loadArtworkData(for: $0) == nil } ?? false
        let needsNextArtwork = nextArtURL.map { !$0.isEmpty && widgetSnapshotStore.loadArtworkData(for: $0) == nil } ?? false

        if (needsCurrentArtwork || needsNextArtwork), let httpClient {
            artworkCacheTask?.cancel()
            let onChanged = onWidgetSnapshotChanged
            artworkCacheTask = Task {
                var downloadedCurrent = false
                if needsCurrentArtwork, let urlString = currentArtURL, let url = URL(string: urlString) {
                    let request = HTTPRequest(url: url, method: .get, timeoutInterval: 10)
                    if let response = try? await httpClient.send(request),
                       (200 ..< 300).contains(response.statusCode),
                       !response.body.isEmpty {
                        let processed = WidgetArtworkDownsampler.makeWidgetThumbnailData(from: response.body) ?? response.body
                        widgetSnapshotStore.saveArtworkData(processed, for: urlString)
                        downloadedCurrent = true
                    }
                }

                if needsNextArtwork, let urlString = nextArtURL, let url = URL(string: urlString) {
                    let request = HTTPRequest(url: url, method: .get, timeoutInterval: 10)
                    if let response = try? await httpClient.send(request),
                       (200 ..< 300).contains(response.statusCode),
                       !response.body.isEmpty {
                        let processed = WidgetArtworkDownsampler.makeWidgetThumbnailData(from: response.body) ?? response.body
                        widgetSnapshotStore.saveArtworkData(processed, for: urlString)
                    }
                }

                guard !Task.isCancelled else { return }
                if shouldReload || downloadedCurrent {
                    onChanged?()
                }
            }
            // If current artwork is not yet cached, wait for artworkCacheTask to trigger ONE clean reload
            // instead of firing two rapid reloads that WidgetKit would throttle/drop.
            if needsCurrentArtwork {
                return
            }
        }

        if shouldReload {
            onWidgetSnapshotChanged?()
        }
    }

    private static func requiresTimelineReload(
        previous: WidgetPlaybackSnapshot?,
        next: WidgetPlaybackSnapshot
    ) -> Bool {
        guard let previous else { return true }
        if previous.isAuthenticated != next.isAuthenticated
            || previous.trackURI != next.trackURI
            || previous.isPlaying != next.isPlaying
            || previous.isCurrentTrackSaved != next.isCurrentTrackSaved
            || previous.deviceName != next.deviceName
            || previous.isNoActiveDevice != next.isNoActiveDevice
            || previous.repeatMode != next.repeatMode
            || previous.upcomingTracks.first?.trackURI != next.upcomingTracks.first?.trackURI
            || previous.rateLimitCooldownUntil != next.rateLimitCooldownUntil {
            return true
        }
        // Detect manual seek jumps (> 4 seconds drift from expected linear playback).
        let expected = previous.estimatedProgressMs(at: next.updatedAt)
        return abs(expected - next.progressMs) > 4_000
    }

    public func clearError() {
        lastErrorMessage = nil
    }

    public func clearState() {
        pollingTask?.cancel()
        pollingTask = nil
        seekDebounceTask?.cancel()
        seekDebounceTask = nil
        volumeDebounceTask?.cancel()
        volumeDebounceTask = nil
        reconciliationTask?.cancel()
        reconciliationTask = nil
        artworkCacheTask?.cancel()
        artworkCacheTask = nil

        playbackState = nil
        devices = []
        queue = nil
        isCurrentTrackSaved = nil
        isNoActiveDevice = false
        rateLimitCooldownUntil = nil
        rateLimitReason = nil
        lastSyncedAt = nil
        lastErrorMessage = nil
        scrubbingProgressMs = nil
        updateAnchor(progressMs: 0, isPlaying: false)
        publishWidgetSnapshot(isAuthenticated: false, forceReload: true)
    }

    // MARK: - Adaptive Polling Engine

    func computeNextPollDelay() -> Duration {
        if let cooldownUntil = rateLimitCooldownUntil {
            let remaining = cooldownUntil.timeIntervalSince(clock.wallNow())
            if remaining > 0 {
                return .milliseconds(Int64(ceil(remaining * 1000)))
            }
        }

        guard let state = playbackState, state.isPlaying else {
            return timing.pausedPollInterval
        }

        let totalMs = state.item?.effectiveDurationMs ?? 0
        if totalMs > 0 {
            let currentMs = interpolatedProgressMs()
            let remainingMs = max(0, totalMs - currentMs)
            let boundaryDelay = Duration.milliseconds(remainingMs) + timing.trackEndBuffer
            if boundaryDelay < timing.playingPollInterval {
                return max(.milliseconds(250), boundaryDelay)
            }
        }

        return timing.playingPollInterval
    }

    private func startPollingLoop() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self else { return }
            await refreshPlaybackState(includeQueue: true)

            while !Task.isCancelled && isForegroundActive {
                let nextDelay = computeNextPollDelay()
                currentPollingIntervalSeconds = nextDelay.timeIntervalSeconds
                do {
                    try await clock.sleep(for: nextDelay)
                } catch {
                    break
                }
                guard !Task.isCancelled && isForegroundActive else { break }
                clearRateLimitIfExpired()
                await refreshPlaybackState(includeQueue: false)
            }
        }
    }

    private func scheduleReconciliation(includeQueue: Bool = false) {
        reconciliationTask?.cancel()
        reconciliationTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await clock.sleep(for: timing.reconciliationDelay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await refreshPlaybackState(includeQueue: includeQueue)
        }
    }

    private func playDefaultOrFirstDevice() async {
        await refreshDevices()
        if let firstDevice = devices.first(where: \.isActive) ?? devices.first {
            await transferPlayback(to: firstDevice, play: true)
        } else {
            isNoActiveDevice = true
            lastErrorMessage = SpotifyError.noActiveDevice.localizedDescription
        }
    }

    private func syncCurrentTrackSavedStatus(uri: String?) async {
        guard let uri, !uri.isEmpty else {
            isCurrentTrackSaved = nil
            return
        }
        do {
            let map = try await libraryService.checkSaved(uris: [uri])
            isCurrentTrackSaved = map[uri] ?? false
        } catch {
            // Non-fatal metadata check; don't block playback state updates.
        }
    }

    private func applyServerPlaybackState(_ state: PlaybackState) {
        playbackState = state
        updateAnchor(progressMs: state.progressMs ?? 0, isPlaying: state.isPlaying)
    }

    private func updateAnchor(progressMs: Int, isPlaying: Bool) {
        anchorProgressMs = max(0, progressMs)
        anchorInstant = clock.monotonicNow()
        isAnchorPlaying = isPlaying
    }

    private func clampProgress(_ progressMs: Int) -> Int {
        let maxDuration = durationMs
        if maxDuration > 0 {
            return max(0, min(progressMs, maxDuration))
        }
        return max(0, progressMs)
    }

    private func clearRateLimitIfExpired() {
        if let cooldownUntil = rateLimitCooldownUntil, cooldownUntil <= clock.wallNow() {
            rateLimitCooldownUntil = nil
            rateLimitReason = nil
        }
    }

    private func handleError(_ error: Error, triggerDeviceFallbackIfNeeded: Bool) async {
        if let spotifyError = error as? SpotifyError {
            switch spotifyError {
            case .rateLimited(let retryAfterSeconds, let reason):
                rateLimitCooldownUntil = clock.wallNow().addingTimeInterval(retryAfterSeconds)
                rateLimitReason = reason
                lastErrorMessage = spotifyError.localizedDescription
                publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
                return
            case .noActiveDevice:
                isNoActiveDevice = true
                lastErrorMessage = spotifyError.localizedDescription
                if triggerDeviceFallbackIfNeeded {
                    await refreshDevices()
                }
                publishWidgetSnapshot(isAuthenticated: true, forceReload: true)
                return
            default:
                lastErrorMessage = spotifyError.localizedDescription
                return
            }
        }
        lastErrorMessage = error.localizedDescription
    }
}
