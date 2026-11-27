import Foundation
import Observation

@MainActor
@Observable
public final class AppSessionStore {
    public enum SessionPhase: Equatable, Sendable {
        case loading
        case needsClientID
        case unauthenticated
        case authenticated(SpotifyUser)
    }

    public struct ActionFeedback: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let message: String
        public let systemImage: String
        public let isError: Bool

        public init(
            id: UUID = UUID(),
            message: String,
            systemImage: String = "checkmark.circle.fill",
            isError: Bool = false
        ) {
            self.id = id
            self.message = message
            self.systemImage = systemImage
            self.isError = isError
        }
    }

    public private(set) var phase: SessionPhase = .loading
    public private(set) var clientIDStatus: ResolvedClientID
    public private(set) var isAuthenticating = false
    public private(set) var errorMessage: String?
    public private(set) var actionFeedback: ActionFeedback?

    public let authManager: AuthManager
    public let apiClient: any SpotifyAPIClientProtocol
    public let userService: any UserServicing
    public let playerStore: PlayerStore
    public let libraryStore: LibraryStore
    public let searchStore: SearchStore
    public let lyricsStore: LyricsStore

    private let clock: any NeoifyClock
    private var pendingAuthRequest: AuthorizationRequest?
    private var feedbackDismissTask: Task<Void, Never>?

    public convenience init(
        keychain: any KeychainStoring = SystemKeychainStore(),
        httpClient: any HTTPClientProtocol = URLSessionHTTPClient(),
        clock: any NeoifyClock = SystemNeoifyClock()
    ) {
        let clientIDConfig = ClientIDConfiguration(keychain: keychain)
        let authManager = AuthManager(
            httpClient: httpClient,
            keychain: keychain,
            clientIDConfig: clientIDConfig
        )
        let apiClient = SpotifyAPIClient(httpClient: httpClient, authManager: authManager)
        let userService = UserService(apiClient: apiClient)
        let playerService = PlayerService(apiClient: apiClient)
        let playlistService = PlaylistService(apiClient: apiClient)
        let libraryService = LibraryService(apiClient: apiClient)
        let searchService = SearchService(apiClient: apiClient)
        let lyricsService = LRCLIBLyricsService(httpClient: httpClient)

        self.init(
            authManager: authManager,
            apiClient: apiClient,
            userService: userService,
            playerStore: PlayerStore(
                playerService: playerService,
                libraryService: libraryService,
                clock: clock
            ),
            libraryStore: LibraryStore(
                playlistService: playlistService,
                libraryService: libraryService
            ),
            searchStore: SearchStore(searchService: searchService, clock: clock),
            lyricsStore: LyricsStore(lyricsService: lyricsService),
            clock: clock
        )
    }

    public init(
        authManager: AuthManager,
        apiClient: any SpotifyAPIClientProtocol,
        userService: any UserServicing,
        playerStore: PlayerStore,
        libraryStore: LibraryStore,
        searchStore: SearchStore? = nil,
        lyricsStore: LyricsStore? = nil,
        clock: any NeoifyClock = SystemNeoifyClock()
    ) {
        self.authManager = authManager
        self.apiClient = apiClient
        self.userService = userService
        self.playerStore = playerStore
        self.libraryStore = libraryStore
        self.searchStore = searchStore ?? SearchStore(searchService: SearchService(apiClient: apiClient), clock: clock)
        self.lyricsStore = lyricsStore ?? LyricsStore(lyricsService: LRCLIBLyricsService(httpClient: URLSessionHTTPClient()))
        self.clock = clock
        self.clientIDStatus = ResolvedClientID(
            clientID: nil,
            source: .unconfigured,
            keychainOverrideValue: nil,
            buildDefaultValue: nil
        )
    }

    public var currentUser: SpotifyUser? {
        if case .authenticated(let user) = phase {
            return user
        }
        return nil
    }

    public func bootstrap() async {
        phase = .loading
        errorMessage = nil

        do {
            clientIDStatus = try await authManager.resolvedClientID()
        } catch {
            errorMessage = error.localizedDescription
            phase = .needsClientID
            return
        }

        guard clientIDStatus.isConfigured else {
            phase = .needsClientID
            return
        }

        do {
            let storedTokens = try await authManager.loadStoredTokens()
            guard storedTokens != nil else {
                phase = .unauthenticated
                return
            }

            let user = try await userService.fetchCurrentUser()
            phase = .authenticated(user)
            playerStore.setForegroundActive(true)
            await libraryStore.loadPlaylists(reset: true)
            await libraryStore.loadSavedTracks(reset: true)
        } catch let error as SpotifyError {
            switch error {
            case .unauthenticated, .tokenRefreshFailed:
                try? await authManager.signOut()
                phase = .unauthenticated
                errorMessage = nil
            case .missingClientID:
                phase = .needsClientID
            default:
                errorMessage = error.localizedDescription
                phase = .unauthenticated
            }
        } catch {
            errorMessage = error.localizedDescription
            phase = .unauthenticated
        }
    }

    public func saveClientIDOverride(_ rawClientID: String) async {
        errorMessage = nil
        do {
            let previousID = clientIDStatus.clientID
            clientIDStatus = try await authManager.saveClientIDOverride(rawClientID)
            if previousID != clientIDStatus.clientID {
                playerStore.clearState()
                libraryStore.clearState()
                searchStore.clearState()
                lyricsStore.clearState()
                dismissFeedback()
                phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func clearClientIDOverride() async {
        errorMessage = nil
        do {
            let previousID = clientIDStatus.clientID
            clientIDStatus = try await authManager.clearClientIDOverride()
            if previousID != clientIDStatus.clientID {
                playerStore.clearState()
                libraryStore.clearState()
                searchStore.clearState()
                lyricsStore.clearState()
                dismissFeedback()
                phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func prepareAuthorizationRequest(showDialog: Bool = false) async throws -> AuthorizationRequest {
        errorMessage = nil
        let request = try await authManager.makeAuthorizationRequest(showDialog: showDialog)
        pendingAuthRequest = request
        isAuthenticating = true
        return request
    }

    public func cancelPendingAuthorization(message: String? = nil) {
        pendingAuthRequest = nil
        isAuthenticating = false
        if let message, !message.isEmpty {
            errorMessage = message
        }
    }

    public func handleAuthorizationCallback(_ callbackURL: URL) async {
        defer {
            pendingAuthRequest = nil
            isAuthenticating = false
        }

        guard let request = pendingAuthRequest else {
            return
        }

        do {
            _ = try await authManager.completeAuthorization(callbackURL: callbackURL, request: request)
            let user = try await userService.fetchCurrentUser()
            errorMessage = nil
            phase = .authenticated(user)
            playerStore.setForegroundActive(true)
            await libraryStore.loadPlaylists(reset: true)
            await libraryStore.loadSavedTracks(reset: true)
        } catch {
            errorMessage = error.localizedDescription
            phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
        }
    }

    public func signOut() async {
        errorMessage = nil
        try? await authManager.signOut()
        playerStore.clearState()
        libraryStore.clearState()
        searchStore.clearState()
        lyricsStore.clearState()
        dismissFeedback()
        phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
    }

    public func setAppVisibility(_ visible: Bool) {
        guard case .authenticated = phase else {
            playerStore.setForegroundActive(false)
            return
        }
        playerStore.setForegroundActive(visible)
    }

    public func toggleTrackFavorite(uri: String) async {
        if let updated = await libraryStore.toggleSaved(uri: uri) {
            playerStore.syncSavedStateFromExternalToggle(uri: uri, isSaved: updated)
        }
    }

    public func toggleCurrentTrackFavorite() async {
        guard let uri = playerStore.currentTrack?.uri else { return }
        await playerStore.toggleCurrentTrackFavorite()
        if let saved = playerStore.isCurrentTrackSaved {
            libraryStore.syncSavedStateFromExternalToggle(uri: uri, isSaved: saved)
        }
    }

    @discardableResult
    public func addTrackToQueue(_ track: SpotifyTrack) async -> Bool {
        let succeeded = await playerStore.addTrackToQueue(uri: track.uri)
        if succeeded {
            showFeedback("已添加到待播队列：\(track.name)", systemImage: "text.badge.plus")
        } else {
            showFeedback(
                playerStore.lastErrorMessage ?? "添加到队列失败",
                systemImage: "exclamationmark.triangle.fill",
                isError: true
            )
        }
        return succeeded
    }

    @discardableResult
    public func createPlaylist(
        name: String,
        description: String? = nil,
        isPublic: Bool = false
    ) async -> SpotifyPlaylist? {
        if let created = await libraryStore.createPlaylist(
            name: name,
            description: description,
            isPublic: isPublic
        ) {
            showFeedback("已创建歌单「\(created.name)」", systemImage: "music.note.list")
            return created
        } else {
            showFeedback(
                libraryStore.lastErrorMessage ?? "创建歌单失败",
                systemImage: "exclamationmark.triangle.fill",
                isError: true
            )
            return nil
        }
    }

    @discardableResult
    public func addTrack(_ track: SpotifyTrack, to playlist: SpotifyPlaylist) async -> Bool {
        let succeeded = await libraryStore.addTracksToPlaylist(
            playlistID: playlist.id,
            uris: [track.uri]
        )
        if succeeded {
            showFeedback("已添加到「\(playlist.name)」", systemImage: "checkmark.circle.fill")
        } else {
            showFeedback(
                libraryStore.lastErrorMessage ?? "添加到歌单失败",
                systemImage: "exclamationmark.triangle.fill",
                isError: true
            )
        }
        return succeeded
    }

    @discardableResult
    public func removeTrack(_ track: SpotifyTrack, from playlist: SpotifyPlaylist) async -> Bool {
        let succeeded = await libraryStore.removeTracksFromPlaylist(
            playlistID: playlist.id,
            uris: [track.uri],
            snapshotID: playlist.snapshotID
        )
        if succeeded {
            showFeedback("已从「\(playlist.name)」移除", systemImage: "minus.circle.fill")
        } else {
            showFeedback(
                libraryStore.lastErrorMessage ?? "移除曲目失败",
                systemImage: "exclamationmark.triangle.fill",
                isError: true
            )
        }
        return succeeded
    }

    public func showFeedback(
        _ message: String,
        systemImage: String = "checkmark.circle.fill",
        isError: Bool = false,
        duration: Duration = .seconds(2.4)
    ) {
        feedbackDismissTask?.cancel()
        let feedback = ActionFeedback(
            message: message,
            systemImage: systemImage,
            isError: isError
        )
        actionFeedback = feedback
        feedbackDismissTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await clock.sleep(for: duration)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            if actionFeedback?.id == feedback.id {
                actionFeedback = nil
            }
        }
    }

    public func dismissFeedback() {
        feedbackDismissTask?.cancel()
        feedbackDismissTask = nil
        actionFeedback = nil
    }

    public func clearError() {
        errorMessage = nil
    }
}
