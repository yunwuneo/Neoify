import Foundation
import Observation

@MainActor
@Observable
public final class BackendSessionStore {
    public enum Phase: Equatable, Sendable {
        case unconfigured
        case signedOut
        case signedIn(BackendUser)
    }

    public private(set) var phase: Phase = .unconfigured
    public private(set) var serverStatus: ResolvedBackendServer
    public private(set) var healthStatus: BackendHealthStatus?
    public private(set) var isBusy = false
    public private(set) var isTestingConnection = false
    public private(set) var errorMessage: String?

    public let authManager: BackendAuthManager
    public let apiClient: any BackendAPIClientProtocol
    public var onAuthStateChanged: (@MainActor (Bool) -> Void)?

    public convenience init(
        keychain: any KeychainStoring = SystemKeychainStore(),
        httpClient: any HTTPClientProtocol = URLSessionHTTPClient()
    ) {
        let configuration = BackendConfiguration(keychain: keychain)
        let authManager = BackendAuthManager(
            httpClient: httpClient,
            keychain: keychain,
            configuration: configuration
        )
        let apiClient = BackendAPIClient(httpClient: httpClient, authManager: authManager)
        self.init(authManager: authManager, apiClient: apiClient)
    }

    public init(
        authManager: BackendAuthManager,
        apiClient: any BackendAPIClientProtocol
    ) {
        self.authManager = authManager
        self.apiClient = apiClient
        self.serverStatus = ResolvedBackendServer(
            baseURL: nil,
            source: .unconfigured,
            keychainOverrideURL: nil,
            buildDefaultURL: nil
        )
    }

    public var currentUser: BackendUser? {
        if case .signedIn(let user) = phase {
            return user
        }
        return nil
    }

    public var isConfigured: Bool {
        serverStatus.isConfigured
    }

    public var isSignedIn: Bool {
        currentUser != nil
    }

    public func bootstrap() async {
        errorMessage = nil
        do {
            serverStatus = try await authManager.resolvedServer()
        } catch {
            phase = .unconfigured
            return
        }

        guard serverStatus.isConfigured else {
            phase = .unconfigured
            healthStatus = nil
            return
        }

        do {
            let storedTokens = try await authManager.loadStoredTokens()
            guard storedTokens != nil else {
                phase = .signedOut
                return
            }

            let user = try await apiClient.fetchCurrentUser()
            phase = .signedIn(user)
            onAuthStateChanged?(true)
        } catch let error as BackendError {
            switch error {
            case .unauthenticated, .tokenRefreshFailed:
                try? await authManager.clearLocalTokens()
                phase = .signedOut
            case .unconfiguredServer:
                phase = .unconfigured
            default:
                // Local-first guarantee: keep app usable if self-hosted backend is temporarily unreachable.
                phase = .signedOut
                errorMessage = error.localizedDescription
            }
        } catch {
            phase = .signedOut
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func saveServerURL(_ rawURL: String) async -> Bool {
        errorMessage = nil
        healthStatus = nil
        do {
            let previousURL = serverStatus.baseURL
            serverStatus = try await authManager.saveServerURLOverride(rawURL)
            if previousURL != serverStatus.baseURL {
                phase = serverStatus.isConfigured ? .signedOut : .unconfigured
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func clearServerURL() async {
        errorMessage = nil
        healthStatus = nil
        do {
            serverStatus = try await authManager.clearServerURLOverride()
            phase = serverStatus.isConfigured ? .signedOut : .unconfigured
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func testConnection() async -> Bool {
        guard serverStatus.isConfigured else {
            errorMessage = BackendError.unconfiguredServer.localizedDescription
            healthStatus = nil
            return false
        }

        isTestingConnection = true
        errorMessage = nil
        defer { isTestingConnection = false }

        do {
            let status = try await apiClient.checkHealth()
            healthStatus = status
            return status.isHealthy
        } catch {
            healthStatus = nil
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func register(
        email: String,
        password: String,
        displayName: String? = nil,
        deviceName: String? = nil
    ) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        do {
            let response = try await authManager.register(
                email: email,
                password: password,
                displayName: displayName,
                deviceName: deviceName
            )
            phase = .signedIn(response.user)
            onAuthStateChanged?(true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func login(
        email: String,
        password: String,
        deviceName: String? = nil
    ) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        do {
            let response = try await authManager.login(
                email: email,
                password: password,
                deviceName: deviceName
            )
            phase = .signedIn(response.user)
            onAuthStateChanged?(true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func signInWithApple(
        identityToken: String,
        nonce: String? = nil,
        displayName: String? = nil,
        deviceName: String? = nil
    ) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        do {
            let response = try await authManager.signInWithApple(
                identityToken: identityToken,
                nonce: nonce,
                displayName: displayName,
                deviceName: deviceName
            )
            phase = .signedIn(response.user)
            onAuthStateChanged?(true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func refreshProfile() async -> Bool {
        guard serverStatus.isConfigured else { return false }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        do {
            let user = try await apiClient.fetchCurrentUser()
            phase = .signedIn(user)
            return true
        } catch let error as BackendError {
            if case .unauthenticated = error {
                phase = .signedOut
            } else if case .tokenRefreshFailed = error {
                phase = .signedOut
            }
            errorMessage = error.localizedDescription
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func signOut(allDevices: Bool = false) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }

        try? await authManager.logout(allDevices: allDevices)
        phase = serverStatus.isConfigured ? .signedOut : .unconfigured
        onAuthStateChanged?(false)
    }

    public func clearError() {
        errorMessage = nil
    }
}
