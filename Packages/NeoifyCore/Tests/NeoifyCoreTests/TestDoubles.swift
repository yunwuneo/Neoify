import Foundation
@testable import NeoifyCore

actor MockHTTPClient: HTTPClientProtocol {
    typealias Handler = @Sendable (HTTPRequest, Int) async throws -> HTTPResponse

    private(set) var recordedRequests: [HTTPRequest] = []
    private var handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let index = recordedRequests.count
        recordedRequests.append(request)
        return try await handler(request, index)
    }

    func requestCount() -> Int {
        recordedRequests.count
    }

    func requests() -> [HTTPRequest] {
        recordedRequests
    }
}

final class TestClock: NeoifyClock, @unchecked Sendable {
    private let lock = NSLock()
    private var currentMonotonic: ContinuousClock.Instant
    private var currentWall: Date
    private let realSleepNanoseconds: UInt64

    init(
        wallNow: Date = Date(timeIntervalSince1970: 1_780_000_000),
        realSleepNanoseconds: UInt64 = 5_000_000
    ) {
        self.currentMonotonic = ContinuousClock().now
        self.currentWall = wallNow
        self.realSleepNanoseconds = realSleepNanoseconds
    }

    func monotonicNow() -> ContinuousClock.Instant {
        lock.withLock { currentMonotonic }
    }

    func wallNow() -> Date {
        lock.withLock { currentWall }
    }

    func advance(by duration: Duration) {
        lock.withLock {
            currentMonotonic = currentMonotonic.advanced(by: duration)
            currentWall = currentWall.addingTimeInterval(duration.timeIntervalSeconds)
        }
    }

    func sleep(for duration: Duration) async throws {
        try await Task.sleep(nanoseconds: realSleepNanoseconds)
        try Task.checkCancellation()
    }
}

actor MockPlayerService: PlayerServicing {
    var playbackStateResult: Result<PlaybackState?, Error> = .success(nil)
    var devicesResult: Result<[PlaybackDevice], Error> = .success([])
    var queueResult: Result<PlaybackQueue, Error> = .success(PlaybackQueue(currentlyPlaying: nil, queue: []))
    var recentlyPlayedResult: Result<SpotifyRecentlyPlayedResponse, Error> = .success(SpotifyRecentlyPlayedResponse(items: []))

    var playError: Error?
    var pauseError: Error?
    var nextError: Error?
    var previousError: Error?
    var seekError: Error?
    var repeatError: Error?
    var volumeError: Error?
    var shuffleError: Error?
    var transferError: Error?

    private(set) var fetchStateCalls = 0
    private(set) var fetchDevicesCalls = 0
    private(set) var fetchRecentlyPlayedCalls: [(limit: Int, afterMs: Int64?)] = []
    private(set) var seekCalls: [Int] = []
    private(set) var volumeCalls: [Int] = []
    private(set) var playCalls = 0
    private(set) var pauseCalls = 0
    private(set) var shuffleCalls: [Bool] = []
    private(set) var repeatCalls: [RepeatMode] = []
    private(set) var transferCalls: [(String, Bool)] = []

    func setPlaybackState(_ result: Result<PlaybackState?, Error>) {
        playbackStateResult = result
    }

    func setDevices(_ result: Result<[PlaybackDevice], Error>) {
        devicesResult = result
    }

    func setRecentlyPlayed(_ result: Result<SpotifyRecentlyPlayedResponse, Error>) {
        recentlyPlayedResult = result
    }

    func setPauseError(_ error: Error?) {
        pauseError = error
    }

    func setShuffleError(_ error: Error?) {
        shuffleError = error
    }

    func setRepeatError(_ error: Error?) {
        repeatError = error
    }

    func setSeekError(_ error: Error?) {
        seekError = error
    }

    func setVolumeError(_ error: Error?) {
        volumeError = error
    }

    func fetchPlaybackState() async throws -> PlaybackState? {
        fetchStateCalls += 1
        return try playbackStateResult.get()
    }

    func fetchAvailableDevices() async throws -> [PlaybackDevice] {
        fetchDevicesCalls += 1
        return try devicesResult.get()
    }

    func fetchQueue() async throws -> PlaybackQueue {
        try queueResult.get()
    }

    func fetchRecentlyPlayed(limit: Int, afterMs: Int64?) async throws -> SpotifyRecentlyPlayedResponse {
        fetchRecentlyPlayedCalls.append((limit: limit, afterMs: afterMs))
        return try recentlyPlayedResult.get()
    }

    func transferPlayback(deviceID: String, play: Bool) async throws {
        transferCalls.append((deviceID, play))
        if let transferError { throw transferError }
    }

    func play(
        deviceID: String?,
        contextURI: String?,
        uris: [String]?,
        offsetURI: String?,
        offsetPosition: Int?,
        positionMs: Int?
    ) async throws {
        playCalls += 1
        if let playError { throw playError }
    }

    func pause(deviceID: String?) async throws {
        pauseCalls += 1
        if let pauseError { throw pauseError }
    }

    func skipToNext(deviceID: String?) async throws {
        if let nextError { throw nextError }
    }

    func skipToPrevious(deviceID: String?) async throws {
        if let previousError { throw previousError }
    }

    func seek(positionMs: Int, deviceID: String?) async throws {
        seekCalls.append(positionMs)
        if let seekError { throw seekError }
        if case .success(var state?) = playbackStateResult {
            state.progressMs = positionMs
            playbackStateResult = .success(state)
        }
    }

    func setRepeatMode(_ mode: RepeatMode, deviceID: String?) async throws {
        repeatCalls.append(mode)
        if let repeatError { throw repeatError }
    }

    func setVolume(percent: Int, deviceID: String?) async throws {
        volumeCalls.append(percent)
        if let volumeError { throw volumeError }
        if case .success(var state?) = playbackStateResult {
            state.device?.volumePercent = percent
            playbackStateResult = .success(state)
        }
    }

    func setShuffle(_ enabled: Bool, deviceID: String?) async throws {
        shuffleCalls.append(enabled)
        if let shuffleError { throw shuffleError }
    }

    func addToQueue(uri: String, deviceID: String?) async throws {}
}

actor MockLibraryService: LibraryServicing {
    let savedTracksPages: [Int: Result<SpotifyPaging<SpotifySavedTrack>, SpotifyError>]
    var savedMap: [String: Bool] = [:]
    var saveError: Error?
    var removeError: Error?
    private(set) var savedCalls: [[String]] = []
    private(set) var removedCalls: [[String]] = []

    init(savedTracksPages: [Int: Result<SpotifyPaging<SpotifySavedTrack>, SpotifyError>] = [:]) {
        self.savedTracksPages = savedTracksPages
    }

    func setSavedMap(_ map: [String: Bool]) {
        savedMap = map
    }

    func setSaveError(_ error: Error?) {
        saveError = error
    }

    func fetchSavedTracks(limit: Int, offset: Int) async throws -> SpotifyPaging<SpotifySavedTrack> {
        try savedTracksPages[offset]?.get() ?? SpotifyPaging(items: [], total: 0)
    }

    func checkSaved(uris: [String]) async throws -> [String: Bool] {
        var result: [String: Bool] = [:]
        for uri in uris {
            result[uri] = savedMap[uri] ?? false
        }
        return result
    }

    func save(uris: [String]) async throws {
        savedCalls.append(uris)
        if let saveError { throw saveError }
        for uri in uris {
            savedMap[uri] = true
        }
    }

    func remove(uris: [String]) async throws {
        removedCalls.append(uris)
        if let removeError { throw removeError }
        for uri in uris {
            savedMap[uri] = false
        }
    }
}
