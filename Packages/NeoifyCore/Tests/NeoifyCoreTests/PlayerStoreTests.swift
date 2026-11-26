import Foundation
import Testing
@testable import NeoifyCore

@Suite("PlayerStore State Machine")
@MainActor
struct PlayerStoreTests {
    private func sampleState(
        isPlaying: Bool = true,
        progressMs: Int = 30_000,
        durationMs: Int = 180_000,
        shuffle: Bool = false,
        repeatMode: RepeatMode = .off,
        volume: Int = 65
    ) -> PlaybackState {
        PlaybackState(
            device: PlaybackDevice(
                id: "dev_mac",
                isActive: true,
                name: "MacBook Pro",
                type: "Computer",
                volumePercent: volume,
                supportsVolume: true
            ),
            repeatState: repeatMode,
            shuffleState: shuffle,
            progressMs: progressMs,
            isPlaying: isPlaying,
            item: SpotifyTrack(
                id: "trk_1",
                uri: "spotify:track:trk_1",
                name: "Neon Skyline",
                durationMs: durationMs,
                artists: [SpotifyArtist(name: "Synthwave")]
            )
        )
    }

    @Test("Monotonic clock interpolates progress linearly while playing and freezes when paused")
    func monotonicProgressInterpolation() async {
        let clock = TestClock()
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        await playerService.setPlaybackState(.success(sampleState(isPlaying: true, progressMs: 10_000, durationMs: 25_000)))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock
        )

        await store.refreshPlaybackState()
        #expect(store.interpolatedProgressMs() == 10_000)

        clock.advance(by: .seconds(5))
        #expect(store.interpolatedProgressMs() == 15_000)

        // Clamps to duration
        clock.advance(by: .seconds(30))
        #expect(store.interpolatedProgressMs() == 25_000)

        // Paused state stays frozen
        await playerService.setPlaybackState(.success(sampleState(isPlaying: false, progressMs: 12_000, durationMs: 25_000)))
        await store.refreshPlaybackState()
        clock.advance(by: .seconds(10))
        #expect(store.interpolatedProgressMs() == 12_000)
    }

    @Test("Adaptive polling uses 6s when playing, 25s when paused, and +500ms near track end")
    func adaptivePollingDelays() async {
        let clock = TestClock()
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock
        )

        await playerService.setPlaybackState(.success(sampleState(isPlaying: true, progressMs: 30_000, durationMs: 180_000)))
        await store.refreshPlaybackState()
        #expect(store.computeNextPollDelay() == .seconds(6))

        // Near track end: 2s remaining -> 2s + 500ms = 2.5s
        await playerService.setPlaybackState(.success(sampleState(isPlaying: true, progressMs: 178_000, durationMs: 180_000)))
        await store.refreshPlaybackState()
        #expect(store.computeNextPollDelay() == .milliseconds(2500))

        // Paused -> 25s
        await playerService.setPlaybackState(.success(sampleState(isPlaying: false, progressMs: 30_000, durationMs: 180_000)))
        await store.refreshPlaybackState()
        #expect(store.computeNextPollDelay() == .seconds(25))
    }

    @Test("Optimistic play/pause, shuffle, repeat and favorite roll back on failure")
    func optimisticUpdatesRollbackOnFailure() async {
        let clock = TestClock()
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let initial = sampleState(isPlaying: true, shuffle: false, repeatMode: .off)
        await playerService.setPlaybackState(.success(initial))
        await libraryService.setSavedMap(["spotify:track:trk_1": false])

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock
        )
        await store.refreshPlaybackState()
        #expect(store.isPlaying == true)
        #expect(store.isCurrentTrackSaved == false)

        await playerService.setPauseError(SpotifyError.transportError("offline"))
        await store.togglePlayPause()
        #expect(store.isPlaying == true) // rolled back
        #expect(store.lastErrorMessage != nil)

        await playerService.setShuffleError(SpotifyError.transportError("offline"))
        await store.toggleShuffle()
        #expect(store.shuffleEnabled == false) // rolled back

        await playerService.setRepeatError(SpotifyError.transportError("offline"))
        await store.cycleRepeatMode()
        #expect(store.repeatMode == .off) // rolled back

        await libraryService.setSaveError(SpotifyError.forbidden(message: "denied"))
        await store.toggleCurrentTrackFavorite()
        #expect(store.isCurrentTrackSaved == false) // rolled back
    }

    @Test("Rapid seek and volume updates debounce into single API calls")
    func debouncedSeekAndVolume() async throws {
        let clock = TestClock(realSleepNanoseconds: 15_000_000)
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        await playerService.setPlaybackState(.success(sampleState(isPlaying: true, progressMs: 10_000, volume: 50)))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock,
            timing: PlayerStore.TimingConfiguration(
                playingPollInterval: .seconds(6),
                pausedPollInterval: .seconds(25),
                trackEndBuffer: .milliseconds(500),
                controlDebounce: .milliseconds(20),
                reconciliationDelay: .milliseconds(200)
            )
        )
        await store.refreshPlaybackState()

        store.scheduleDebouncedSeek(progressMs: 40_000)
        store.scheduleDebouncedSeek(progressMs: 55_000)
        store.scheduleDebouncedSeek(progressMs: 70_000)

        store.setVolumeDebounced(60)
        store.setVolumeDebounced(75)
        store.setVolumeDebounced(82)

        try await Task.sleep(for: .milliseconds(60))

        #expect(await playerService.seekCalls == [70_000])
        #expect(await playerService.volumeCalls == [82])
        #expect(store.volumePercent == 82)
    }

    @Test("204 No Content triggers device fallback discovery and 429 enforces cooldown")
    func noActiveDeviceAndRateLimitCooldown() async {
        let clock = TestClock()
        let playerService = MockPlayerService()
        let libraryService = MockLibraryService()
        let desktopDevice = PlaybackDevice(
            id: "dev_1",
            isActive: false,
            name: "Studio Mac",
            type: "Computer",
            volumePercent: 80,
            supportsVolume: true
        )
        await playerService.setPlaybackState(.success(nil))
        await playerService.setDevices(.success([desktopDevice]))

        let store = PlayerStore(
            playerService: playerService,
            libraryService: libraryService,
            clock: clock
        )

        await store.refreshPlaybackState()
        #expect(store.isNoActiveDevice == true)
        #expect(store.devices == [desktopDevice])
        #expect(await playerService.fetchDevicesCalls == 1)

        // Simulate 429 QUOTA_EXCEEDED
        await playerService.setPlaybackState(.failure(SpotifyError.rateLimited(retryAfterSeconds: 30, reason: "QUOTA_EXCEEDED")))
        await store.refreshPlaybackState()
        #expect(store.isRateLimited == true)
        #expect(store.rateLimitReason == "QUOTA_EXCEEDED")
        #expect(store.rateLimitRemainingSeconds == 30)

        let callsBeforeCooldownRefresh = await playerService.fetchStateCalls
        await store.refreshPlaybackState()
        #expect(await playerService.fetchStateCalls == callsBeforeCooldownRefresh)

        clock.advance(by: .seconds(31))
        #expect(store.isRateLimited == false)
    }
}
