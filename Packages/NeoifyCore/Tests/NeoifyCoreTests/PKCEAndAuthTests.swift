import Foundation
import Testing
@testable import NeoifyCore

@Suite("PKCE, Client ID & AuthManager")
struct PKCEAndAuthTests {
    @Test("PKCE S256 matches RFC 7636 Appendix B test vector")
    func pkceRFC7636Vector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let expectedChallenge = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        #expect(PKCEGenerator.codeChallenge(for: verifier) == expectedChallenge)
    }

    @Test("Generated PKCE verifier is URL-safe and within 43..128 characters")
    func pkceVerifierConstraints() {
        let challenge = PKCEGenerator.generateChallenge()
        #expect(challenge.codeVerifier.count >= 43 && challenge.codeVerifier.count <= 128)
        #expect(!challenge.codeVerifier.contains("+"))
        #expect(!challenge.codeVerifier.contains("/"))
        #expect(!challenge.codeVerifier.contains("="))
        #expect(!challenge.codeChallenge.contains("="))
        #expect(challenge.codeChallenge == PKCEGenerator.codeChallenge(for: challenge.codeVerifier))
    }

    @Test("Authorization URL contains neoify://callback, S256 and exact required scopes")
    func authorizationURLStructure() throws {
        let pkce = PKCEChallenge(
            codeVerifier: "verifier_1234567890123456789012345678901234567890",
            codeChallenge: "challenge_abc",
            state: "state_xyz"
        )
        let request = try PKCEGenerator.makeAuthorizationRequest(
            clientID: "abcdef1234567890abcdef1234567890",
            pkce: pkce
        )
        let components = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false))
        let query = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
                item.value.map { (item.name, $0) }
            }
        )

        #expect(components.scheme == "https")
        #expect(components.host == "accounts.spotify.com")
        #expect(components.path == "/authorize")
        #expect(query["redirect_uri"] == "neoify://callback")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["code_challenge"] == "challenge_abc")
        #expect(query["state"] == "state_xyz")
        #expect(query["response_type"] == "code")
        #expect(query["scope"] == SpotifyOAuthConfiguration.requiredScopes.joined(separator: " "))
    }

    @Test("Callback parser validates state and extracts code or error")
    func callbackURLParsing() throws {
        let validURL = URL(string: "neoify://callback?code=auth_code_99&state=expected_state")!
        let code = try PKCEGenerator.parseCallbackURL(validURL, expectedState: "expected_state")
        #expect(code == "auth_code_99")

        let mismatchedState = URL(string: "neoify://callback?code=auth_code_99&state=wrong")!
        #expect(throws: SpotifyError.self) {
            _ = try PKCEGenerator.parseCallbackURL(mismatchedState, expectedState: "expected_state")
        }

        let deniedURL = URL(string: "neoify://callback?error=access_denied&state=expected_state")!
        #expect(throws: SpotifyError.oauthDenied("access_denied")) {
            _ = try PKCEGenerator.parseCallbackURL(deniedURL, expectedState: "expected_state")
        }
    }

    @Test("Client ID resolution prioritizes Keychain override over build default")
    func clientIDPriority() throws {
        let keychain = InMemoryKeychainStore()
        let config = ClientIDConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "builddefault1234567890abcdef1234" }
        )

        let initial = try config.resolve()
        #expect(initial.source == .buildDefault)
        #expect(initial.clientID == "builddefault1234567890abcdef1234")

        let overridden = try config.saveOverride("override1234567890abcdef12345678")
        #expect(overridden.source == .keychainOverride)
        #expect(overridden.clientID == "override1234567890abcdef12345678")

        let reverted = try config.clearOverride()
        #expect(reverted.source == .buildDefault)
        #expect(reverted.clientID == "builddefault1234567890abcdef1234")

        // Unexpanded Xcode variable should be treated as unconfigured.
        let unexpandedConfig = ClientIDConfiguration(
            keychain: InMemoryKeychainStore(),
            buildDefaultProvider: { "$(SPOTIFY_DEFAULT_CLIENT_ID)" }
        )
        let unconfigured = try unexpandedConfig.resolve()
        #expect(unconfigured.source == .unconfigured)
        #expect(unconfigured.clientID == nil)
    }

    @Test("Single-flight token refresh coalesces concurrent callers into one /api/token request")
    func singleFlightRefreshConcurrency() async throws {
        let keychain = InMemoryKeychainStore()
        let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

        let expiredTokens = AuthTokens(
            accessToken: "stale_access_token",
            refreshToken: "initial_refresh_token",
            expiresAt: fixedNow.addingTimeInterval(15) // within 60s expiry leeway
        )
        try keychain.writeCodable(expiredTokens, for: .authTokens)

        let httpClient = MockHTTPClient { request, _ in
            #expect(request.url == SpotifyOAuthConfiguration.tokenURL)
            try await Task.sleep(for: .milliseconds(40))
            let json = """
            {
              "access_token": "fresh_access_token_42",
              "token_type": "Bearer",
              "expires_in": 3600,
              "refresh_token": "rotated_refresh_token_42"
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(json.utf8))
        }

        let config = ClientIDConfiguration(
            keychain: keychain,
            buildDefaultProvider: { "clientid1234567890abcdef12345678" }
        )
        let authManager = AuthManager(
            httpClient: httpClient,
            keychain: keychain,
            clientIDConfig: config,
            nowProvider: { fixedNow }
        )

        let results = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0 ..< 12 {
                group.addTask {
                    try await authManager.validAccessToken()
                }
            }
            var tokens: [String] = []
            for try await token in group {
                tokens.append(token)
            }
            return tokens
        }

        #expect(results.count == 12)
        #expect(results.allSatisfy { $0 == "fresh_access_token_42" })
        #expect(await httpClient.requestCount() == 1)

        let persisted = try keychain.readCodable(AuthTokens.self, for: .authTokens)
        #expect(persisted?.accessToken == "fresh_access_token_42")
        #expect(persisted?.refreshToken == "rotated_refresh_token_42")
    }
}
