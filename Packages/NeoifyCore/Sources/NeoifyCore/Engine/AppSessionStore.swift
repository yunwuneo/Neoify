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

    public private(set) var phase: SessionPhase = .loading
    public private(set) var clientIDStatus: ResolvedClientID
    public private(set) var isAuthenticating = false
    public private(set) var errorMessage: String?

    public let authManager: AuthManager
    public let apiClient: any SpotifyAPIClientProtocol
    public let userService: any UserServicing
    public let playerStore: PlayerStore
    public let libraryStore: LibraryStore

    private var pendingAuthRequest: AuthorizationRequest?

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
            )
        )
    }

    public init(
        authManager: AuthManager,
        apiClient: any SpotifyAPIClientProtocol,
        userService: any UserServicing,
        playerStore: PlayerStore,
        libraryStore: LibraryStore
    ) {
        self.authManager = authManager
        self.apiClient = apiClient
        self.userService = userService
        self.playerStore = playerStore
        self.libraryStore = libraryStore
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

    public func clearError() {
        errorMessage = nil
    }
}
