import Foundation

public protocol PlayerServicing: Sendable {
    func fetchPlaybackState() async throws -> PlaybackState?
    func fetchAvailableDevices() async throws -> [PlaybackDevice]
    func fetchQueue() async throws -> PlaybackQueue
    func fetchRecentlyPlayed(limit: Int, afterMs: Int64?) async throws -> SpotifyRecentlyPlayedResponse
    func transferPlayback(deviceID: String, play: Bool) async throws
    func play(
        deviceID: String?,
        contextURI: String?,
        uris: [String]?,
        offsetURI: String?,
        offsetPosition: Int?,
        positionMs: Int?
    ) async throws
    func pause(deviceID: String?) async throws
    func skipToNext(deviceID: String?) async throws
    func skipToPrevious(deviceID: String?) async throws
    func seek(positionMs: Int, deviceID: String?) async throws
    func setRepeatMode(_ mode: RepeatMode, deviceID: String?) async throws
    func setVolume(percent: Int, deviceID: String?) async throws
    func setShuffle(_ enabled: Bool, deviceID: String?) async throws
    func addToQueue(uri: String, deviceID: String?) async throws
}

public final class PlayerService: PlayerServicing, Sendable {
    private let apiClient: any SpotifyAPIClientProtocol

    public init(apiClient: any SpotifyAPIClientProtocol) {
        self.apiClient = apiClient
    }

    public func fetchPlaybackState() async throws -> PlaybackState? {
        try await apiClient.requestOptional(.playbackState, as: PlaybackState.self)
    }

    public func fetchAvailableDevices() async throws -> [PlaybackDevice] {
        let response = try await apiClient.request(.availableDevices, as: PlaybackDevicesResponse.self)
        return response.devices
    }

    public func fetchQueue() async throws -> PlaybackQueue {
        try await apiClient.request(.playbackQueue, as: PlaybackQueue.self)
    }

    public func fetchRecentlyPlayed(
        limit: Int = 50,
        afterMs: Int64? = nil
    ) async throws -> SpotifyRecentlyPlayedResponse {
        try await apiClient.request(
            .recentlyPlayed(limit: limit, afterMs: afterMs),
            as: SpotifyRecentlyPlayedResponse.self
        )
    }

    public func transferPlayback(deviceID: String, play: Bool) async throws {
        let endpoint = try SpotifyEndpoint.transferPlayback(deviceID: deviceID, play: play)
        try await apiClient.send(endpoint)
    }

    public func play(
        deviceID: String? = nil,
        contextURI: String? = nil,
        uris: [String]? = nil,
        offsetURI: String? = nil,
        offsetPosition: Int? = nil,
        positionMs: Int? = nil
    ) async throws {
        let endpoint = try SpotifyEndpoint.startOrResumePlayback(
            deviceID: deviceID,
            contextURI: contextURI,
            uris: uris,
            offsetURI: offsetURI,
            offsetPosition: offsetPosition,
            positionMs: positionMs
        )
        try await apiClient.send(endpoint)
    }

    public func pause(deviceID: String? = nil) async throws {
        try await apiClient.send(.pausePlayback(deviceID: deviceID))
    }

    public func skipToNext(deviceID: String? = nil) async throws {
        try await apiClient.send(.skipToNext(deviceID: deviceID))
    }

    public func skipToPrevious(deviceID: String? = nil) async throws {
        try await apiClient.send(.skipToPrevious(deviceID: deviceID))
    }

    public func seek(positionMs: Int, deviceID: String? = nil) async throws {
        try await apiClient.send(.seek(positionMs: positionMs, deviceID: deviceID))
    }

    public func setRepeatMode(_ mode: RepeatMode, deviceID: String? = nil) async throws {
        try await apiClient.send(.setRepeatMode(state: mode.rawValue, deviceID: deviceID))
    }

    public func setVolume(percent: Int, deviceID: String? = nil) async throws {
        try await apiClient.send(.setVolume(percent: percent, deviceID: deviceID))
    }

    public func setShuffle(_ enabled: Bool, deviceID: String? = nil) async throws {
        try await apiClient.send(.setShuffle(state: enabled, deviceID: deviceID))
    }

    public func addToQueue(uri: String, deviceID: String? = nil) async throws {
        try await apiClient.send(.addToQueue(uri: uri, deviceID: deviceID))
    }
}
