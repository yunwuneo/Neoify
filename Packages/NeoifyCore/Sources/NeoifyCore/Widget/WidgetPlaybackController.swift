import Foundation

public struct WidgetTimelinePayload: Sendable, Equatable {
    public let snapshot: WidgetPlaybackSnapshot
    public let artworkByURL: [String: Data]

    public init(snapshot: WidgetPlaybackSnapshot, artworkByURL: [String: Data] = [:]) {
        self.snapshot = snapshot
        self.artworkByURL = artworkByURL
    }

    public func artworkData(for targetSnapshot: WidgetPlaybackSnapshot) -> Data? {
        guard let urlString = targetSnapshot.artworkURLString, !urlString.isEmpty else { return nil }
        return artworkByURL[urlString]
    }
}

/// Headless playback & snapshot controller designed for WidgetKit timelines and AppIntents.
/// Runs directly against Spotify Web API (2026) when shared credentials exist, while strictly
/// respecting rate limits (429) and avoiding excessive background polling.
public final class WidgetPlaybackController: Sendable {
    private let authManager: AuthManager
    private let playerService: any PlayerServicing
    private let libraryService: any LibraryServicing
    private let httpClient: any HTTPClientProtocol
    private let snapshotStore: any WidgetSnapshotStoring
    private let clock: any NeoifyClock
    private let reconciliationDelay: Duration

    public init(
        authManager: AuthManager,
        playerService: any PlayerServicing,
        libraryService: any LibraryServicing,
        httpClient: any HTTPClientProtocol = URLSessionHTTPClient(),
        snapshotStore: any WidgetSnapshotStoring = SharedWidgetSnapshotStore(),
        clock: any NeoifyClock = SystemNeoifyClock(),
        reconciliationDelay: Duration = .milliseconds(450)
    ) {
        self.authManager = authManager
        self.playerService = playerService
        self.libraryService = libraryService
        self.httpClient = httpClient
        self.snapshotStore = snapshotStore
        self.clock = clock
        self.reconciliationDelay = reconciliationDelay
    }

    public static func makeDefault(bundle: Bundle = .main) -> WidgetPlaybackController {
        let keychain = SystemKeychainStore(
            accessGroup: NeoifySharedIdentifiers.resolvedKeychainAccessGroup(bundle: bundle)
        )
        let httpClient = URLSessionHTTPClient()
        let clientIDConfig = ClientIDConfiguration(
            keychain: keychain,
            buildDefaultProvider: {
                bundle.object(forInfoDictionaryKey: ClientIDConfiguration.infoPlistKey) as? String
            }
        )
        let authManager = AuthManager(
            httpClient: httpClient,
            keychain: keychain,
            clientIDConfig: clientIDConfig
        )
        let apiClient = SpotifyAPIClient(httpClient: httpClient, authManager: authManager)
        let snapshotStore = SharedWidgetSnapshotStore(
            appGroupID: NeoifySharedIdentifiers.resolvedAppGroupID(bundle: bundle)
        )

        return WidgetPlaybackController(
            authManager: authManager,
            playerService: PlayerService(apiClient: apiClient),
            libraryService: LibraryService(apiClient: apiClient),
            httpClient: httpClient,
            snapshotStore: snapshotStore
        )
    }

    public func cachedSnapshot() -> WidgetPlaybackSnapshot {
        snapshotStore.loadSnapshot() ?? .unauthenticated(updatedAt: clock.wallNow())
    }

    public func cachedArtworkData(for snapshot: WidgetPlaybackSnapshot) -> Data? {
        guard let urlString = snapshot.artworkURLString, !urlString.isEmpty else { return nil }
        return snapshotStore.loadArtworkData(for: urlString)
    }

    /// Loads the latest playback snapshot AND ensures downsampled artwork bytes are ready in memory
    /// (for both the current track and the next queued track) before WidgetKit archives timeline entries.
    public func loadTimelinePayload(
        maxAgeSeconds: TimeInterval = 15,
        force: Bool = false
    ) async -> WidgetTimelinePayload {
        let snapshot = await refreshSnapshotIfNeeded(maxAgeSeconds: maxAgeSeconds, force: force)
        var artworkMap: [String: Data] = [:]

        if let currentURL = snapshot.artworkURLString, !currentURL.isEmpty,
           let data = await ensureArtworkData(for: currentURL) {
            artworkMap[currentURL] = data
        }

        if let nextURL = snapshot.upcomingTracks.first?.artworkURLString,
           !nextURL.isEmpty,
           artworkMap[nextURL] == nil,
           let nextData = await ensureArtworkData(for: nextURL) {
            artworkMap[nextURL] = nextData
        }

        return WidgetTimelinePayload(snapshot: snapshot, artworkByURL: artworkMap)
    }

    @discardableResult
    public func refreshSnapshotIfNeeded(
        maxAgeSeconds: TimeInterval = 15,
        force: Bool = false
    ) async -> WidgetPlaybackSnapshot {
        let now = clock.wallNow()
        let existing = snapshotStore.loadSnapshot()

        // Respect active 429 cooldown without making any network requests.
        if let existing, existing.isRateLimited(at: now) {
            _ = await ensureArtworkData(for: existing.artworkURLString)
            return existing
        }

        // Fast path: reuse recent snapshot written by the main app or a recent intent,
        // ONLY if the track has NOT already reached its end time.
        if !force,
           let existing,
           existing.isAuthenticated,
           !existing.hasTrackEnded(at: now),
           now.timeIntervalSince(existing.updatedAt) < maxAgeSeconds {
            _ = await ensureArtworkData(for: existing.artworkURLString)
            return existing
        }

        // Check stored OAuth tokens before hitting Spotify API.
        guard (try? await authManager.loadStoredTokens()) != nil else {
            if let existing, existing.isAuthenticated {
                _ = await ensureArtworkData(for: existing.artworkURLString)
                return existing
            }
            let unauth = WidgetPlaybackSnapshot.unauthenticated(updatedAt: now)
            snapshotStore.saveSnapshot(unauth)
            return unauth
        }

        do {
            let state = try await playerService.fetchPlaybackState()
            let refreshedNow = clock.wallNow()

            if let state {
                let trackURI = state.item?.uri
                var isSaved = (existing?.trackURI == trackURI) ? existing?.isCurrentTrackSaved : nil
                if let trackURI, isSaved == nil {
                    if let map = try? await libraryService.checkSaved(uris: [trackURI]) {
                        isSaved = map[trackURI] ?? false
                    }
                }

                // Fetch upcoming queue when playing (or track changed) so iOS widgets can predictively
                // transition to the next track at exact track end even if iOS defers network wakeups.
                var queue: PlaybackQueue?
                let shouldRefreshQueue = state.isPlaying && (
                    existing?.trackURI != trackURI
                    || (existing?.upcomingTracks.isEmpty ?? true)
                    || force
                )
                if shouldRefreshQueue {
                    queue = try? await playerService.fetchQueue()
                } else if let existing, existing.trackURI == trackURI, !existing.upcomingTracks.isEmpty {
                    let preserved = existing.upcomingTracks.map { item in
                        SpotifyTrack(
                            id: item.trackID,
                            uri: item.trackURI,
                            name: item.trackName,
                            durationMs: item.durationMs,
                            artists: [SpotifyArtist(name: item.artistNames)],
                            album: item.albumTitle.map {
                                SpotifyAlbum(
                                    name: $0,
                                    images: item.artworkURLString.map { [SpotifyImage(url: $0)] }
                                )
                            },
                            images: item.artworkURLString.map { [SpotifyImage(url: $0)] }
                        )
                    }
                    queue = PlaybackQueue(currentlyPlaying: state.item, queue: preserved)
                }

                let updated = WidgetPlaybackSnapshot.from(
                    playbackState: state,
                    queue: queue,
                    isAuthenticated: true,
                    isCurrentTrackSaved: isSaved,
                    isNoActiveDevice: false,
                    rateLimitCooldownUntil: nil,
                    activeDevice: state.device,
                    progressMs: state.progressMs ?? 0,
                    now: refreshedNow
                )
                snapshotStore.saveSnapshot(updated)
                _ = await ensureArtworkData(for: updated.artworkURLString)
                if let nextURL = updated.upcomingTracks.first?.artworkURLString {
                    _ = await ensureArtworkData(for: nextURL)
                }
                return updated
            } else {
                let devices = (try? await playerService.fetchAvailableDevices()) ?? []
                let active = devices.first(where: \.isActive) ?? devices.first
                let idle = WidgetPlaybackSnapshot.from(
                    playbackState: nil,
                    queue: nil,
                    isAuthenticated: true,
                    isCurrentTrackSaved: nil,
                    isNoActiveDevice: true,
                    rateLimitCooldownUntil: nil,
                    activeDevice: active,
                    progressMs: 0,
                    now: refreshedNow
                )
                snapshotStore.saveSnapshot(idle)
                return idle
            }
        } catch let error as SpotifyError {
            return handleError(error, existing: existing, now: clock.wallNow())
        } catch {
            return existing ?? .unauthenticated(updatedAt: now)
        }
    }

    @discardableResult
    public func togglePlayPause() async -> WidgetPlaybackSnapshot {
        let now = clock.wallNow()
        let existing = cachedSnapshot()
        guard (try? await authManager.loadStoredTokens()) != nil else {
            return existing
        }
        guard !existing.isRateLimited(at: now) else { return existing }

        let targetPlaying = !existing.isPlaying
        let currentProgress = existing.estimatedProgressMs(at: now)

        do {
            if targetPlaying {
                try await playWithDeviceFallback(preferredDeviceID: existing.deviceID)
            } else {
                try await playerService.pause(deviceID: existing.deviceID)
            }
            let optimistic = existing.withUpdatedControl(
                isPlaying: targetPlaying,
                progressMs: currentProgress,
                updatedAt: clock.wallNow()
            )
            snapshotStore.saveSnapshot(optimistic)
            try? await clock.sleep(for: reconciliationDelay)
            return await refreshSnapshotIfNeeded(maxAgeSeconds: 0, force: true)
        } catch let error as SpotifyError {
            return handleError(error, existing: existing, now: clock.wallNow())
        } catch {
            return existing
        }
    }

    @discardableResult
    public func skipToNext() async -> WidgetPlaybackSnapshot {
        let now = clock.wallNow()
        let existing = cachedSnapshot()
        guard (try? await authManager.loadStoredTokens()) != nil else { return existing }
        guard !existing.isRateLimited(at: now) else { return existing }

        do {
            try await playerService.skipToNext(deviceID: existing.deviceID)
            try? await clock.sleep(for: reconciliationDelay)
            return await refreshSnapshotIfNeeded(maxAgeSeconds: 0, force: true)
        } catch let error as SpotifyError {
            return handleError(error, existing: existing, now: clock.wallNow())
        } catch {
            return existing
        }
    }

    @discardableResult
    public func skipToPrevious() async -> WidgetPlaybackSnapshot {
        let now = clock.wallNow()
        let existing = cachedSnapshot()
        guard (try? await authManager.loadStoredTokens()) != nil else { return existing }
        guard !existing.isRateLimited(at: now) else { return existing }

        do {
            try await playerService.skipToPrevious(deviceID: existing.deviceID)
            try? await clock.sleep(for: reconciliationDelay)
            return await refreshSnapshotIfNeeded(maxAgeSeconds: 0, force: true)
        } catch let error as SpotifyError {
            return handleError(error, existing: existing, now: clock.wallNow())
        } catch {
            return existing
        }
    }

    @discardableResult
    public func toggleFavorite() async -> WidgetPlaybackSnapshot {
        let now = clock.wallNow()
        let existing = cachedSnapshot()
        guard let uri = existing.trackURI, !uri.isEmpty else { return existing }
        guard (try? await authManager.loadStoredTokens()) != nil else { return existing }
        guard !existing.isRateLimited(at: now) else { return existing }

        let targetSaved = !(existing.isCurrentTrackSaved ?? false)
        do {
            if targetSaved {
                try await libraryService.save(uris: [uri])
            } else {
                try await libraryService.remove(uris: [uri])
            }
            let updated = existing.withUpdatedControl(
                isCurrentTrackSaved: targetSaved,
                updatedAt: clock.wallNow()
            )
            snapshotStore.saveSnapshot(updated)
            return updated
        } catch let error as SpotifyError {
            return handleError(error, existing: existing, now: clock.wallNow())
        } catch {
            return existing
        }
    }

    private func playWithDeviceFallback(preferredDeviceID: String?) async throws {
        do {
            try await playerService.play(
                deviceID: preferredDeviceID,
                contextURI: nil,
                uris: nil,
                offsetURI: nil,
                offsetPosition: nil,
                positionMs: nil
            )
        } catch SpotifyError.noActiveDevice {
            let devices = try await playerService.fetchAvailableDevices()
            guard let target = devices.first(where: \.isActive) ?? devices.first,
                  let targetID = target.id, !targetID.isEmpty else {
                throw SpotifyError.noActiveDevice
            }
            try await playerService.transferPlayback(deviceID: targetID, play: true)
        }
    }

    private func handleError(
        _ error: SpotifyError,
        existing: WidgetPlaybackSnapshot?,
        now: Date
    ) -> WidgetPlaybackSnapshot {
        switch error {
        case .rateLimited(let retryAfterSeconds, _):
            let cooldownUntil = now.addingTimeInterval(retryAfterSeconds)
            let updated = (existing ?? WidgetPlaybackSnapshot(isAuthenticated: true, updatedAt: now))
                .withUpdatedControl(rateLimitCooldownUntil: cooldownUntil, updatedAt: now)
            snapshotStore.saveSnapshot(updated)
            return updated
        case .unauthenticated, .tokenRefreshFailed:
            let unauth = WidgetPlaybackSnapshot.unauthenticated(updatedAt: now)
            snapshotStore.saveSnapshot(unauth)
            return unauth
        default:
            return existing ?? .unauthenticated(updatedAt: now)
        }
    }

    private func ensureArtworkData(for urlString: String?) async -> Data? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if let cached = snapshotStore.loadArtworkData(for: urlString), !cached.isEmpty {
            return cached
        }
        guard let url = URL(string: urlString) else { return nil }
        let request = HTTPRequest(url: url, method: .get, timeoutInterval: 10)
        guard let response = try? await httpClient.send(request),
              (200 ..< 300).contains(response.statusCode),
              !response.body.isEmpty else {
            return nil
        }
        let processed = WidgetArtworkDownsampler.makeWidgetThumbnailData(from: response.body) ?? response.body
        snapshotStore.saveArtworkData(processed, for: urlString)
        return processed
    }
}
