import Foundation

public actor AuthManager {
    private let httpClient: any HTTPClientProtocol
    private let keychain: any KeychainStoring
    private let clientIDConfig: ClientIDConfiguration
    private let nowProvider: @Sendable () -> Date

    private var cachedTokens: AuthTokens?
    private var inFlightRefreshTask: Task<AuthTokens, Error>?

    public init(
        httpClient: any HTTPClientProtocol,
        keychain: any KeychainStoring,
        clientIDConfig: ClientIDConfiguration,
        nowProvider: @escaping @Sendable () -> Date = { .now }
    ) {
        self.httpClient = httpClient
        self.keychain = keychain
        self.clientIDConfig = clientIDConfig
        self.nowProvider = nowProvider
    }

    public func resolvedClientID() throws -> ResolvedClientID {
        try clientIDConfig.resolve()
    }

    public func loadStoredTokens() throws -> AuthTokens? {
        if let cachedTokens {
            return cachedTokens
        }
        let stored = try keychain.readCodable(AuthTokens.self, for: .authTokens)
        cachedTokens = stored
        return stored
    }

    /// Ensures existing Keychain credentials (tokens & BYOK Client ID) are placed in the shared
    /// Keychain Access Group so iOS/macOS Widget extensions can authenticate independently in the background.
    public func migrateCredentialsToSharedGroupIfNeeded() {
        keychain.migrateToSharedAccessGroupIfNeeded(for: KeychainKey.authTokens.rawValue)
        keychain.migrateToSharedAccessGroupIfNeeded(for: KeychainKey.userClientID.rawValue)
    }

    public func makeAuthorizationRequest(showDialog: Bool = false) throws -> AuthorizationRequest {
        let resolved = try clientIDConfig.resolve()
        guard let clientID = resolved.clientID else {
            throw SpotifyError.missingClientID
        }
        return try PKCEGenerator.makeAuthorizationRequest(
            clientID: clientID,
            showDialog: showDialog
        )
    }

    public func completeAuthorization(
        callbackURL: URL,
        request: AuthorizationRequest
    ) async throws -> AuthTokens {
        let code = try PKCEGenerator.parseCallbackURL(callbackURL, expectedState: request.pkce.state)
        return try await exchangeAuthorizationCode(
            code: code,
            codeVerifier: request.pkce.codeVerifier,
            clientID: request.clientID
        )
    }

    public func exchangeAuthorizationCode(
        code: String,
        codeVerifier: String,
        clientID: String
    ) async throws -> AuthTokens {
        let formBody = Self.formURLEncoded([
            ("client_id", clientID),
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", SpotifyOAuthConfiguration.redirectURI),
            ("code_verifier", codeVerifier)
        ])

        let request = HTTPRequest(
            url: SpotifyOAuthConfiguration.tokenURL,
            method: .post,
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json"
            ],
            body: formBody
        )

        let response = try await httpClient.send(request)
        let payload = try Self.decodeTokenResponse(response)
        guard let refreshToken = payload.refreshToken, !refreshToken.isEmpty else {
            throw SpotifyError.tokenRefreshFailed("Missing refresh_token in authorization response.")
        }

        let tokens = AuthTokens(
            accessToken: payload.accessToken,
            refreshToken: refreshToken,
            tokenType: payload.tokenType ?? "Bearer",
            expiresAt: nowProvider().addingTimeInterval(TimeInterval(payload.expiresIn)),
            scope: payload.scope
        )
        try persistTokens(tokens)
        return tokens
    }

    public func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        guard let tokens = try loadStoredTokens() else {
            throw SpotifyError.unauthenticated
        }

        if !forceRefresh && !tokens.isExpiringSoon(within: 60, now: nowProvider()) {
            return tokens.accessToken
        }

        let refreshed = try await refreshTokensSingleFlight(existingTokens: tokens)
        return refreshed.accessToken
    }

    public func signOut() throws {
        inFlightRefreshTask?.cancel()
        inFlightRefreshTask = nil
        cachedTokens = nil
        try keychain.deleteValue(for: .authTokens)
    }

    public func saveClientIDOverride(_ clientID: String) throws -> ResolvedClientID {
        let previous = try clientIDConfig.resolve().clientID
        let updated = try clientIDConfig.saveOverride(clientID)
        if previous != updated.clientID {
            try signOut()
        }
        return updated
    }

    public func clearClientIDOverride() throws -> ResolvedClientID {
        let previous = try clientIDConfig.resolve().clientID
        let updated = try clientIDConfig.clearOverride()
        if previous != updated.clientID {
            try signOut()
        }
        return updated
    }

    private func refreshTokensSingleFlight(existingTokens: AuthTokens) async throws -> AuthTokens {
        if let inFlightRefreshTask {
            return try await inFlightRefreshTask.value
        }

        let resolved = try clientIDConfig.resolve()
        guard let clientID = resolved.clientID else {
            throw SpotifyError.missingClientID
        }

        let httpClient = self.httpClient
        let nowProvider = self.nowProvider
        let refreshToken = existingTokens.refreshToken

        let task = Task<AuthTokens, Error> {
            let formBody = Self.formURLEncoded([
                ("client_id", clientID),
                ("grant_type", "refresh_token"),
                ("refresh_token", refreshToken)
            ])
            let request = HTTPRequest(
                url: SpotifyOAuthConfiguration.tokenURL,
                method: .post,
                headers: [
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "application/json"
                ],
                body: formBody
            )
            let response = try await httpClient.send(request)
            let payload = try Self.decodeTokenResponse(response)
            let nextRefreshToken = (payload.refreshToken?.isEmpty == false)
                ? payload.refreshToken!
                : refreshToken
            return AuthTokens(
                accessToken: payload.accessToken,
                refreshToken: nextRefreshToken,
                tokenType: payload.tokenType ?? existingTokens.tokenType,
                expiresAt: nowProvider().addingTimeInterval(TimeInterval(payload.expiresIn)),
                scope: payload.scope ?? existingTokens.scope
            )
        }

        inFlightRefreshTask = task
        defer { inFlightRefreshTask = nil }

        do {
            let newTokens = try await task.value
            try persistTokens(newTokens)
            return newTokens
        } catch let error as SpotifyError {
            if case .tokenRefreshFailed = error {
                try? signOut()
            }
            throw error
        } catch {
            throw error
        }
    }

    private func persistTokens(_ tokens: AuthTokens) throws {
        cachedTokens = tokens
        try keychain.writeCodable(tokens, for: .authTokens)
    }

    private struct TokenResponseDTO: Decodable {
        let accessToken: String
        let tokenType: String?
        let scope: String?
        let expiresIn: Int
        let refreshToken: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case tokenType = "token_type"
            case scope
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
        }
    }

    private struct OAuthErrorDTO: Decodable {
        let error: String?
        let errorDescription: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
        }
    }

    private static func decodeTokenResponse(_ response: HTTPResponse) throws -> TokenResponseDTO {
        guard (200 ..< 300).contains(response.statusCode) else {
            if response.statusCode == 429 {
                let retryAfter = TimeInterval(response.headerValue(for: "Retry-After") ?? "") ?? 5
                throw SpotifyError.rateLimited(retryAfterSeconds: max(1, retryAfter), reason: "TOKEN_RATE_LIMIT")
            }
            let oauthError = try? JSONDecoder().decode(OAuthErrorDTO.self, from: response.body)
            let detail = [oauthError?.error, oauthError?.errorDescription]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: ": ")
            throw SpotifyError.tokenRefreshFailed(detail.isEmpty ? "HTTP \(response.statusCode)" : detail)
        }

        do {
            return try JSONDecoder().decode(TokenResponseDTO.self, from: response.body)
        } catch {
            throw SpotifyError.decodingFailed("Token payload decoding failed: \(error.localizedDescription)")
        }
    }

    static func formURLEncoded(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }
}
