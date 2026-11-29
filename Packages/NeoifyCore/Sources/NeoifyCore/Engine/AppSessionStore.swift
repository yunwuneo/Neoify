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
    public let catalogStore: CatalogStore
    public let artworkPaletteStore: ArtworkPaletteStore
    public let backendSession: BackendSessionStore
    public let scrobbleReporter: ScrobbleReporter
    public let listeningStatsStore: ListeningStatsStore
    public let playlistSnapshotStore: PlaylistSnapshotStore
    public let cloudSyncStore: CloudSyncStore
    public let aiAssistantStore: AIAssistantStore

    private let clock: any NeoifyClock
    private var pendingAuthRequest: AuthorizationRequest?
    private var feedbackDismissTask: Task<Void, Never>?

    public convenience init(
        keychain: any KeychainStoring = SystemKeychainStore(),
        httpClient: any HTTPClientProtocol = URLSessionHTTPClient(),
        clock: any NeoifyClock = SystemNeoifyClock(),
        widgetSnapshotStore: (any WidgetSnapshotStoring)? = SharedWidgetSnapshotStore(),
        onWidgetSnapshotChanged: (@Sendable () -> Void)? = nil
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
        let catalogService = CatalogService(apiClient: apiClient)
        let directLyricsService = LRCLIBLyricsService(httpClient: httpClient)
        let backendSession = BackendSessionStore(
            keychain: keychain,
            httpClient: httpClient
        )
        let enhancedLyricsService = BackendEnhancedLyricsService(
            apiClient: backendSession.apiClient,
            fallbackDirectService: directLyricsService,
            isBackendAvailable: { [weak backendSession] in
                await MainActor.run { backendSession?.isSignedIn ?? false }
            }
        )

        self.init(
            authManager: authManager,
            apiClient: apiClient,
            userService: userService,
            playerStore: PlayerStore(
                playerService: playerService,
                libraryService: libraryService,
                clock: clock,
                widgetSnapshotStore: widgetSnapshotStore,
                playbackCacheStore: FilePlaybackCacheStore(),
                httpClient: httpClient,
                onWidgetSnapshotChanged: onWidgetSnapshotChanged
            ),
            libraryStore: LibraryStore(
                playlistService: playlistService,
                libraryService: libraryService
            ),
            searchStore: SearchStore(searchService: searchService, clock: clock),
            lyricsStore: LyricsStore(lyricsService: enhancedLyricsService),
            catalogStore: CatalogStore(catalogService: catalogService, searchService: searchService),
            artworkPaletteStore: ArtworkPaletteStore(
                httpClient: httpClient,
                widgetSnapshotStore: widgetSnapshotStore
            ),
            backendSession: backendSession,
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
        catalogStore: CatalogStore? = nil,
        artworkPaletteStore: ArtworkPaletteStore? = nil,
        backendSession: BackendSessionStore? = nil,
        clock: any NeoifyClock = SystemNeoifyClock()
    ) {
        self.authManager = authManager
        self.apiClient = apiClient
        self.userService = userService
        self.playerStore = playerStore
        self.libraryStore = libraryStore
        let fallbackSearchService = SearchService(apiClient: apiClient)
        self.searchStore = searchStore ?? SearchStore(searchService: fallbackSearchService, clock: clock)
        self.lyricsStore = lyricsStore ?? LyricsStore(lyricsService: LRCLIBLyricsService(httpClient: URLSessionHTTPClient()))
        self.catalogStore = catalogStore ?? CatalogStore(
            catalogService: CatalogService(apiClient: apiClient),
            searchService: fallbackSearchService
        )
        let artworkPaletteStore = artworkPaletteStore ?? ArtworkPaletteStore()
        let backendSession = backendSession ?? BackendSessionStore()
        let scrobbleService = BackendScrobbleService(apiClient: backendSession.apiClient)
        let snapshotService = BackendPlaylistSnapshotService(apiClient: backendSession.apiClient)
        let listeningStatsStore = ListeningStatsStore(
            scrobbleService: scrobbleService,
            isBackendSignedIn: { [weak backendSession] in backendSession?.isSignedIn ?? false }
        )
        let scrobbleReporter = ScrobbleReporter(
            scrobbleService: scrobbleService,
            isUploadAllowed: { [weak backendSession] in backendSession?.isSignedIn ?? false },
            clock: clock,
            onScrobbleFlushed: { [weak listeningStatsStore, weak playerStore] in
                guard let listeningStatsStore else { return }
                let uri = playerStore?.currentTrack?.uri
                Task {
                    if let uri {
                        await listeningStatsStore.loadTrackStat(for: uri, force: true)
                    }
                    await listeningStatsStore.refreshIfLoaded()
                }
            }
        )
        let playlistSnapshotStore = PlaylistSnapshotStore(
            snapshotService: snapshotService,
            playlistService: PlaylistService(apiClient: apiClient),
            libraryService: LibraryService(apiClient: apiClient),
            isBackendSignedIn: { [weak backendSession] in backendSession?.isSignedIn ?? false }
        )
        let syncService = BackendSyncService(apiClient: backendSession.apiClient)
        let cloudSyncStore = CloudSyncStore(
            syncService: syncService,
            isBackendSignedIn: { [weak backendSession] in backendSession?.isSignedIn ?? false }
        )
        let aiService = BackendAIAssistantService(apiClient: backendSession.apiClient)
        let aiAssistantStore = AIAssistantStore(
            aiService: aiService,
            searchService: fallbackSearchService,
            isBackendSignedIn: { [weak backendSession] in backendSession?.isSignedIn ?? false }
        )

        self.artworkPaletteStore = artworkPaletteStore
        self.backendSession = backendSession
        self.scrobbleReporter = scrobbleReporter
        self.listeningStatsStore = listeningStatsStore
        self.playlistSnapshotStore = playlistSnapshotStore
        self.cloudSyncStore = cloudSyncStore
        self.aiAssistantStore = aiAssistantStore
        self.clock = clock
        self.clientIDStatus = ResolvedClientID(
            clientID: nil,
            source: .unconfigured,
            keychainOverrideValue: nil,
            buildDefaultValue: nil
        )

        playerStore.attachScrobbleReporter(scrobbleReporter) { [weak listeningStatsStore] trackURI in
            Task { await listeningStatsStore?.loadTrackStat(for: trackURI) }
        }
        backendSession.onAuthStateChanged = { [weak scrobbleReporter, weak listeningStatsStore, weak playlistSnapshotStore, weak cloudSyncStore, weak aiAssistantStore, weak playerStore] signedIn in
            if signedIn {
                Task {
                    await scrobbleReporter?.flushPending()
                    _ = await cloudSyncStore?.pull(fullRefresh: true)
                    await aiAssistantStore?.refreshStatus()
                    if let uri = playerStore?.currentTrack?.uri {
                        await listeningStatsStore?.loadTrackStat(for: uri, force: true)
                    }
                }
            } else {
                listeningStatsStore?.clearState()
                playlistSnapshotStore?.clearState()
                cloudSyncStore?.clearState()
                aiAssistantStore?.clearState()
            }
        }
    }

    public var currentUser: SpotifyUser? {
        if case .authenticated(let user) = phase {
            return user
        }
        return nil
    }

    public var likedSongsSnapshotID: String? {
        currentUser.map { PlaylistSnapshotStore.likedSongsSnapshotID(for: $0.id) }
    }

    public func bootstrap() async {
        phase = .loading
        errorMessage = nil

        await authManager.migrateCredentialsToSharedGroupIfNeeded()

        Task { [backendSession] in
            await backendSession.bootstrap()
        }

        do {
            clientIDStatus = try await authManager.resolvedClientID()
        } catch {
            errorMessage = error.localizedDescription
            phase = .needsClientID
            return
        }

        guard clientIDStatus.isConfigured else {
            phase = .needsClientID
            playerStore.publishWidgetSnapshot(isAuthenticated: false, forceReload: true)
            return
        }

        do {
            let storedTokens = try await authManager.loadStoredTokens()
            guard storedTokens != nil else {
                phase = .unauthenticated
                playerStore.publishWidgetSnapshot(isAuthenticated: false, forceReload: true)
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
                catalogStore.clearState()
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
                catalogStore.clearState()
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
            scrobbleReporter.markNeedsRecentlyPlayedScope(false)
            playerStore.setForegroundActive(true)
            await libraryStore.loadPlaylists(reset: true)
            await libraryStore.loadSavedTracks(reset: true)
        } catch {
            errorMessage = error.localizedDescription
            phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
        }
    }

    /// Backfills background/offline Spotify listening history and flushes all pending scrobbles.
    @discardableResult
    public func syncListeningArchiveHistory(force: Bool = false) async -> Int {
        let backfilled = await playerStore.syncRecentlyPlayedHistory(force: force)
        _ = await scrobbleReporter.flushPending()
        return backfilled
    }

    public func signOut() async {
        errorMessage = nil
        try? await authManager.signOut()
        scrobbleReporter.resetHistoryCursor()
        playerStore.clearState()
        libraryStore.clearState()
        searchStore.clearState()
        lyricsStore.clearState()
        catalogStore.clearState()
        dismissFeedback()
        phase = clientIDStatus.isConfigured ? .unauthenticated : .needsClientID
    }

    @discardableResult
    public func handleIncomingURL(_ url: URL) async -> NeoifyDeepLink? {
        if url.scheme?.lowercased() == "neoify", url.host?.lowercased() == "callback" {
            await handleAuthorizationCallback(url)
            return nil
        }

        guard let deepLink = NeoifyDeepLink.parse(url) else {
            return nil
        }

        guard case .authenticated = phase else {
            return deepLink
        }

        switch deepLink {
        case .openApp, .openNowPlaying:
            await playerStore.refreshPlaybackState(includeQueue: false)
        case .togglePlayPause:
            await playerStore.togglePlayPause()
        case .skipToNext:
            await playerStore.skipToNext()
        case .skipToPrevious:
            await playerStore.skipToPrevious()
        case .toggleFavorite:
            await toggleCurrentTrackFavorite()
        case .refreshPlayback:
            await playerStore.refreshPlaybackState(includeQueue: true)
        }
        return deepLink
    }

    public func toggleLibraryItemFavorite(uri: String, displayName: String) async {
        if let updated = await libraryStore.toggleSaved(uri: uri) {
            showFeedback(
                updated ? "已收藏「\(displayName)」" : "已取消收藏「\(displayName)」",
                systemImage: updated ? "heart.fill" : "heart.slash"
            )
        } else {
            showFeedback(
                libraryStore.lastErrorMessage ?? "更新收藏状态失败",
                systemImage: "exclamationmark.triangle.fill",
                isError: true
            )
        }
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
