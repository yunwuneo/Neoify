import Foundation
import Testing
@testable import NeoifyCore

@Suite("Phase 5A Backend Auth & Client")
struct Phase5ABackendTests {
    @Test("BackendConfiguration resolves priority Keychain > BuildDefault > Unconfigured and normalizes URL")
    func backendConfigurationPriorityAndNormalization() throws {
        let keychain = InMemoryKeychainStore()
        let config = BackendConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "https://default.neoify.test/" }
        )

        let initial = try config.resolve()
        #expect(initial.source == .buildDefault)
        #expect(initial.baseURL?.absoluteString == "https://default.neoify.test")

        let overridden = try config.saveServerURLOverride("  http://127.0.0.1:8787///  ")
        #expect(overridden.source == .keychainOverride)
        #expect(overridden.baseURL?.absoluteString == "http://127.0.0.1:8787")

        #expect(throws: BackendError.invalidServerURL) {
            _ = try config.saveServerURLOverride("ftp://invalid.host")
        }
        #expect(throws: BackendError.invalidServerURL) {
            _ = try config.saveServerURLOverride("not-a-url")
        }

        let cleared = try config.clearServerURLOverride()
        #expect(cleared.source == .buildDefault)
        #expect(cleared.baseURL?.absoluteString == "https://default.neoify.test")
    }

    @Test("BackendAuthManager registers, logs in, and single-flights concurrent token refreshes")
    func authManagerSingleFlightRefresh() async throws {
        let keychain = InMemoryKeychainStore()
        let config = BackendConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "https://api.neoify.test" }
        )

        let mockHTTP = MockHTTPClient { request, _ in
            switch request.url.path {
            case "/v1/auth/register":
                return Self.authJSONResponse(
                    accessToken: "access-initial",
                    refreshToken: "refresh-1",
                    expiresIn: 10
                )
            case "/v1/auth/refresh":
                try await Task.sleep(nanoseconds: 30_000_000)
                return Self.authJSONResponse(
                    accessToken: "access-refreshed",
                    refreshToken: "refresh-2",
                    expiresIn: 900
                )
            case "/v1/auth/logout":
                return HTTPResponse(statusCode: 204)
            default:
                return HTTPResponse(statusCode: 404)
            }
        }

        let baseDate = Date(timeIntervalSince1970: 1_780_000_000)
        let manager = BackendAuthManager(
            httpClient: mockHTTP,
            keychain: keychain,
            configuration: config,
            nowProvider: { baseDate }
        )

        let auth = try await manager.register(
            email: "neo@example.com",
            password: "StrongPassword123",
            displayName: "Neo"
        )
        #expect(auth.user.email == "neo@example.com")

        // expiresIn = 10s, which is within 60s leeway -> triggers refresh; 8 concurrent calls must coalesce to 1 refresh request.
        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    try await manager.validAccessToken()
                }
            }
            var results: [String] = []
            for try await token in group {
                results.append(token)
            }
            return results
        }

        #expect(tokens.count == 8)
        #expect(tokens.allSatisfy { $0 == "access-refreshed" })

        let refreshCalls = await mockHTTP.requests().filter { $0.url.path == "/v1/auth/refresh" }
        #expect(refreshCalls.count == 1)

        try await manager.logout(allDevices: false)
        let afterLogout = try await manager.loadStoredTokens()
        #expect(afterLogout == nil)
    }

    @Test("BackendAPIClient attaches Bearer token and retries once after 401 refresh")
    func apiClientRefreshesOn401() async throws {
        let keychain = InMemoryKeychainStore()
        let config = BackendConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "https://api.neoify.test" }
        )

        let stored = BackendAuthTokens(
            accessToken: "stale-access",
            refreshToken: "refresh-token-1",
            expiresAt: Date(timeIntervalSince1970: 1_780_005_000)
        )
        try keychain.writeCodable(stored, for: .backendTokens)

        let mockHTTP = MockHTTPClient { request, _ in
            switch request.url.path {
            case "/v1/auth/me":
                if request.headers["Authorization"] == "Bearer stale-access" {
                    let body = #"{"error":{"code":"INVALID_ACCESS_TOKEN","message":"Expired"}}"#
                    return HTTPResponse(statusCode: 401, body: Data(body.utf8))
                }
                if request.headers["Authorization"] == "Bearer fresh-access" {
                    let body = """
                    {"user":{"id":"u-1","email":"neo@example.com","displayName":"Neo","hasPassword":true,"hasAppleSignIn":true,"createdAt":"2026-11-27T10:00:00.000Z","updatedAt":"2026-11-27T10:00:00.000Z"}}
                    """
                    return HTTPResponse(statusCode: 200, body: Data(body.utf8))
                }
                return HTTPResponse(statusCode: 401)
            case "/v1/auth/refresh":
                return Self.authJSONResponse(
                    accessToken: "fresh-access",
                    refreshToken: "refresh-token-2",
                    expiresIn: 900
                )
            default:
                return HTTPResponse(statusCode: 404)
            }
        }

        let manager = BackendAuthManager(
            httpClient: mockHTTP,
            keychain: keychain,
            configuration: config,
            nowProvider: { Date(timeIntervalSince1970: 1_780_000_000) }
        )
        let client = BackendAPIClient(httpClient: mockHTTP, authManager: manager)

        let user = try await client.fetchCurrentUser()
        #expect(user.id == "u-1")
        #expect(user.hasAppleSignIn == true)

        let meCalls = await mockHTTP.requests().filter { $0.url.path == "/v1/auth/me" }
        #expect(meCalls.count == 2)
    }

    @Test("BackendSessionStore manages unconfigured -> configured -> signedIn -> signedOut lifecycle")
    @MainActor
    func backendSessionStoreLifecycle() async {
        let keychain = InMemoryKeychainStore()
        let config = BackendConfiguration(keychain: keychain, buildDefaultProvider: { nil })

        let mockHTTP = MockHTTPClient { request, _ in
            switch request.url.path {
            case "/health":
                let body = #"{"status":"ok","service":"neoify-backend","version":"0.1.0","appleSignInEnabled":true}"#
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            case "/v1/auth/apple":
                return Self.authJSONResponse(
                    accessToken: "apple-access",
                    refreshToken: "apple-refresh",
                    expiresIn: 900,
                    hasPassword: false,
                    hasAppleSignIn: true
                )
            case "/v1/auth/logout":
                return HTTPResponse(statusCode: 204)
            default:
                return HTTPResponse(statusCode: 404)
            }
        }

        let authManager = BackendAuthManager(
            httpClient: mockHTTP,
            keychain: keychain,
            configuration: config
        )
        let apiClient = BackendAPIClient(httpClient: mockHTTP, authManager: authManager)
        let store = BackendSessionStore(authManager: authManager, apiClient: apiClient)

        await store.bootstrap()
        #expect(store.phase == .unconfigured)

        let saved = await store.saveServerURL("https://my-neoify.local")
        #expect(saved == true)
        #expect(store.phase == .signedOut)

        let healthy = await store.testConnection()
        #expect(healthy == true)
        #expect(store.healthStatus?.appleSignInEnabled == true)

        let signedIn = await store.signInWithApple(identityToken: "fake.apple.jwt", nonce: "nonce-1")
        #expect(signedIn == true)
        #expect(store.currentUser?.hasAppleSignIn == true)

        await store.signOut(allDevices: true)
        #expect(store.phase == .signedOut)
    }

    private static func authJSONResponse(
        accessToken: String,
        refreshToken: String,
        expiresIn: Int,
        hasPassword: Bool = true,
        hasAppleSignIn: Bool = false
    ) -> HTTPResponse {
        let body = """
        {
          "user": {
            "id": "u-1",
            "email": "neo@example.com",
            "displayName": "Neo",
            "hasPassword": \(hasPassword ? "true" : "false"),
            "hasAppleSignIn": \(hasAppleSignIn ? "true" : "false"),
            "createdAt": "2026-11-27T10:00:00.000Z",
            "updatedAt": "2026-11-27T10:00:00.000Z"
          },
          "tokens": {
            "accessToken": "\(accessToken)",
            "refreshToken": "\(refreshToken)",
            "tokenType": "Bearer",
            "expiresIn": \(expiresIn)
          }
        }
        """
        return HTTPResponse(statusCode: 200, body: Data(body.utf8))
    }
}
