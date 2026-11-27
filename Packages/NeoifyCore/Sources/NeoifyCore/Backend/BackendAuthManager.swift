import Foundation

public actor BackendAuthManager {
    private let httpClient: any HTTPClientProtocol
    private let keychain: any KeychainStoring
    private let configuration: BackendConfiguration
    private let nowProvider: @Sendable () -> Date

    private var cachedTokens: BackendAuthTokens?
    private var inFlightRefreshTask: Task<BackendAuthTokens, Error>?

    public init(
        httpClient: any HTTPClientProtocol,
        keychain: any KeychainStoring,
        configuration: BackendConfiguration,
        nowProvider: @escaping @Sendable () -> Date = { .now }
    ) {
        self.httpClient = httpClient
        self.keychain = keychain
        self.configuration = configuration
        self.nowProvider = nowProvider
    }

    public func resolvedServer() throws -> ResolvedBackendServer {
        try configuration.resolve()
    }

    public func saveServerURLOverride(_ rawURL: String) throws -> ResolvedBackendServer {
        let previousURL = try configuration.resolve().baseURL
        let updated = try configuration.saveServerURLOverride(rawURL)
        if previousURL != updated.baseURL {
            try clearLocalTokens()
        }
        return updated
    }

    public func clearServerURLOverride() throws -> ResolvedBackendServer {
        let previousURL = try configuration.resolve().baseURL
        let updated = try configuration.clearServerURLOverride()
        if previousURL != updated.baseURL {
            try clearLocalTokens()
        }
        return updated
    }

    public func loadStoredTokens() throws -> BackendAuthTokens? {
        if let cachedTokens {
            return cachedTokens
        }
        let stored = try keychain.readCodable(BackendAuthTokens.self, for: .backendTokens)
        cachedTokens = stored
        return stored
    }

    public func register(
        email: String,
        password: String,
        displayName: String? = nil,
        deviceName: String? = nil
    ) async throws -> BackendAuthResponse {
        struct RegisterRequest: Encodable {
            let email: String
            let password: String
            let displayName: String?
            let deviceName: String?
        }

        let payload = RegisterRequest(
            email: email,
            password: password,
            displayName: displayName,
            deviceName: deviceName
        )
        return try await authenticate(path: "/v1/auth/register", body: payload)
    }

    public func login(
        email: String,
        password: String,
        deviceName: String? = nil
    ) async throws -> BackendAuthResponse {
        struct LoginRequest: Encodable {
            let email: String
            let password: String
            let deviceName: String?
        }

        let payload = LoginRequest(
            email: email,
            password: password,
            deviceName: deviceName
        )
        return try await authenticate(path: "/v1/auth/login", body: payload)
    }

    public func signInWithApple(
        identityToken: String,
        nonce: String? = nil,
        displayName: String? = nil,
        deviceName: String? = nil
    ) async throws -> BackendAuthResponse {
        struct AppleSignInRequest: Encodable {
            let identityToken: String
            let nonce: String?
            let displayName: String?
            let deviceName: String?
        }

        let payload = AppleSignInRequest(
            identityToken: identityToken,
            nonce: nonce,
            displayName: displayName,
            deviceName: deviceName
        )
        return try await authenticate(path: "/v1/auth/apple", body: payload)
    }

    public func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        guard let tokens = try loadStoredTokens() else {
            throw BackendError.unauthenticated
        }

        if !forceRefresh && !tokens.isExpiringSoon(within: 60, now: nowProvider()) {
            return tokens.accessToken
        }

        let refreshed = try await refreshTokensSingleFlight(existingTokens: tokens)
        return refreshed.accessToken
    }

    public func logout(allDevices: Bool = false) async throws {
        let existingTokens = try? loadStoredTokens()
        let baseURL = try? configuration.resolve().baseURL

        if let baseURL, let existingTokens {
            struct LogoutRequest: Encodable {
                let refreshToken: String
                let allDevices: Bool
            }

            if let url = Self.endpointURL(baseURL: baseURL, path: "/v1/auth/logout"),
               let body = try? BackendJSONCoding.makeEncoder().encode(
                   LogoutRequest(refreshToken: existingTokens.refreshToken, allDevices: allDevices)
               ) {
                var headers: [String: String] = [
                    "Content-Type": "application/json",
                    "Accept": "application/json"
                ]
                headers["Authorization"] = "\(existingTokens.tokenType) \(existingTokens.accessToken)"
                let request = HTTPRequest(url: url, method: .post, headers: headers, body: body)
                _ = try? await httpClient.send(request)
            }
        }

        try clearLocalTokens()
    }

    public func clearLocalTokens() throws {
        inFlightRefreshTask?.cancel()
        inFlightRefreshTask = nil
        cachedTokens = nil
        try keychain.deleteValue(for: .backendTokens)
    }

    private func authenticate<Body: Encodable>(
        path: String,
        body: Body
    ) async throws -> BackendAuthResponse {
        let baseURL = try requireBaseURL()
        guard let url = Self.endpointURL(baseURL: baseURL, path: path) else {
            throw BackendError.invalidServerURL
        }

        let encodedBody = try BackendJSONCoding.makeEncoder().encode(body)
        let request = HTTPRequest(
            url: url,
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json"
            ],
            body: encodedBody
        )

        let response = try await sendWrapped(request)
        let authResponse = try Self.decodeAuthResponse(response)
        try persistTokens(from: authResponse.tokens)
        return authResponse
    }

    private func refreshTokensSingleFlight(existingTokens: BackendAuthTokens) async throws -> BackendAuthTokens {
        if let inFlightRefreshTask {
            return try await inFlightRefreshTask.value
        }

        let baseURL = try requireBaseURL()
        guard let url = Self.endpointURL(baseURL: baseURL, path: "/v1/auth/refresh") else {
            throw BackendError.invalidServerURL
        }

        struct RefreshRequest: Encodable {
            let refreshToken: String
        }

        let httpClient = self.httpClient
        let nowProvider = self.nowProvider
        let refreshToken = existingTokens.refreshToken

        let task = Task<BackendAuthTokens, Error> {
            let body = try BackendJSONCoding.makeEncoder().encode(
                RefreshRequest(refreshToken: refreshToken)
            )
            let request = HTTPRequest(
                url: url,
                method: .post,
                headers: [
                    "Content-Type": "application/json",
                    "Accept": "application/json"
                ],
                body: body
            )

            let response: HTTPResponse
            do {
                response = try await httpClient.send(request)
            } catch {
                throw BackendError.transportError(error.localizedDescription)
            }

            if !(200 ..< 300).contains(response.statusCode) {
                let parsed = BackendErrorDecoder.decode(response: response)
                switch parsed {
                case .rateLimited:
                    throw parsed
                case .serverError(let statusCode, let code, let message) where statusCode == 401:
                    throw BackendError.tokenRefreshFailed(code ?? message)
                case .invalidCredentials(let message):
                    throw BackendError.tokenRefreshFailed(message)
                default:
                    throw parsed
                }
            }

            let decoded = try Self.decodeAuthResponse(response)
            return BackendAuthTokens(
                accessToken: decoded.tokens.accessToken,
                refreshToken: decoded.tokens.refreshToken,
                tokenType: decoded.tokens.tokenType,
                expiresAt: nowProvider().addingTimeInterval(TimeInterval(decoded.tokens.expiresIn))
            )
        }

        inFlightRefreshTask = task
        defer { inFlightRefreshTask = nil }

        do {
            let refreshed = try await task.value
            try persistTokens(refreshed)
            return refreshed
        } catch let error as BackendError {
            if case .tokenRefreshFailed = error {
                try? clearLocalTokens()
            }
            throw error
        } catch {
            throw error
        }
    }

    private func requireBaseURL() throws -> URL {
        guard let baseURL = try configuration.resolve().baseURL else {
            throw BackendError.unconfiguredServer
        }
        return baseURL
    }

    private func sendWrapped(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            return try await httpClient.send(request)
        } catch let error as BackendError {
            throw error
        } catch {
            throw BackendError.transportError(error.localizedDescription)
        }
    }

    private func persistTokens(from payload: BackendAuthTokenPayload) throws {
        let tokens = BackendAuthTokens(
            accessToken: payload.accessToken,
            refreshToken: payload.refreshToken,
            tokenType: payload.tokenType,
            expiresAt: nowProvider().addingTimeInterval(TimeInterval(payload.expiresIn))
        )
        try persistTokens(tokens)
    }

    private func persistTokens(_ tokens: BackendAuthTokens) throws {
        cachedTokens = tokens
        try keychain.writeCodable(tokens, for: .backendTokens)
    }

    static func endpointURL(baseURL: URL, path: String) -> URL? {
        let cleanBase = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: cleanBase + cleanPath)
    }

    private static func decodeAuthResponse(_ response: HTTPResponse) throws -> BackendAuthResponse {
        guard (200 ..< 300).contains(response.statusCode) else {
            throw BackendErrorDecoder.decode(response: response)
        }

        do {
            return try BackendJSONCoding.makeDecoder().decode(BackendAuthResponse.self, from: response.body)
        } catch {
            throw BackendError.decodingFailed(error.localizedDescription)
        }
    }
}

enum BackendErrorDecoder {
    private struct Envelope: Decodable {
        struct Payload: Decodable {
            let code: String?
            let message: String?
        }

        let error: Payload?
    }

    static func decode(response: HTTPResponse) -> BackendError {
        if response.statusCode == 429 {
            let retryAfter = TimeInterval(response.headerValue(for: "Retry-After") ?? "") ?? 5
            return .rateLimited(retryAfterSeconds: max(1, retryAfter))
        }

        let envelope = try? JSONDecoder().decode(Envelope.self, from: response.body)
        let code = envelope?.error?.code
        let message = envelope?.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMessage = (message?.isEmpty == false) ? message! : "HTTP \(response.statusCode)"

        switch code {
        case "EMAIL_ALREADY_EXISTS":
            return .emailAlreadyExists
        case "INVALID_CREDENTIALS":
            return .invalidCredentials(resolvedMessage)
        case "APPLE_SIGN_IN_NOT_CONFIGURED":
            return .appleSignInUnavailable(resolvedMessage)
        case "REFRESH_TOKEN_REUSED", "REFRESH_TOKEN_EXPIRED", "INVALID_REFRESH_TOKEN":
            return .tokenRefreshFailed(resolvedMessage)
        default:
            return .serverError(statusCode: response.statusCode, code: code, message: resolvedMessage)
        }
    }
}
