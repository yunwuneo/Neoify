import Foundation

public protocol SpotifyAPIClientProtocol: Sendable {
    func request<T: Decodable & Sendable>(_ endpoint: SpotifyEndpoint, as type: T.Type) async throws -> T
    func requestOptional<T: Decodable & Sendable>(_ endpoint: SpotifyEndpoint, as type: T.Type) async throws -> T?
    func send(_ endpoint: SpotifyEndpoint) async throws
}

public final class SpotifyAPIClient: SpotifyAPIClientProtocol, Sendable {
    private let httpClient: any HTTPClientProtocol
    private let authManager: AuthManager

    public init(httpClient: any HTTPClientProtocol, authManager: AuthManager) {
        self.httpClient = httpClient
        self.authManager = authManager
    }

    public func request<T: Decodable & Sendable>(
        _ endpoint: SpotifyEndpoint,
        as type: T.Type
    ) async throws -> T {
        let response = try await executeWithAuthRetry(endpoint)
        guard !response.body.isEmpty else {
            throw SpotifyError.decodingFailed("Expected JSON body for \(endpoint.path), received empty response.")
        }
        return try decode(T.self, from: response.body)
    }

    public func requestOptional<T: Decodable & Sendable>(
        _ endpoint: SpotifyEndpoint,
        as type: T.Type
    ) async throws -> T? {
        let response = try await executeWithAuthRetry(endpoint)
        if response.statusCode == 204 || response.body.isEmpty {
            return nil
        }
        return try decode(T.self, from: response.body)
    }

    public func send(_ endpoint: SpotifyEndpoint) async throws {
        _ = try await executeWithAuthRetry(endpoint)
    }

    private func executeWithAuthRetry(_ endpoint: SpotifyEndpoint) async throws -> HTTPResponse {
        let initialToken = try await authManager.validAccessToken(forceRefresh: false)
        let firstResponse = try await httpClient.send(endpoint.makeURLRequest(accessToken: initialToken))

        if firstResponse.statusCode == 401 {
            let refreshedToken = try await authManager.validAccessToken(forceRefresh: true)
            let retryResponse = try await httpClient.send(endpoint.makeURLRequest(accessToken: refreshedToken))
            try validate(retryResponse)
            return retryResponse
        }

        try validate(firstResponse)
        return firstResponse
    }

    private func validate(_ response: HTTPResponse) throws {
        if (200 ..< 300).contains(response.statusCode) {
            return
        }

        let envelope = try? JSONDecoder().decode(SpotifyErrorEnvelope.self, from: response.body)
        let message = envelope?.error.message
        let reason = envelope?.error.reason

        switch response.statusCode {
        case 401:
            throw SpotifyError.unauthenticated
        case 403:
            if reason == "PREMIUM_REQUIRED" {
                throw SpotifyError.premiumRequired
            }
            throw SpotifyError.forbidden(message: message)
        case 404:
            if reason == "NO_ACTIVE_DEVICE" || message?.localizedCaseInsensitiveContains("no active device") == true {
                throw SpotifyError.noActiveDevice
            }
            throw SpotifyError.apiError(statusCode: 404, message: message, reason: reason)
        case 429:
            let retryAfterHeader = response.headerValue(for: "Retry-After")
            let retryAfter = max(1, TimeInterval(retryAfterHeader ?? "") ?? 5)
            throw SpotifyError.rateLimited(retryAfterSeconds: retryAfter, reason: reason)
        default:
            throw SpotifyError.apiError(statusCode: response.statusCode, message: message, reason: reason)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw SpotifyError.decodingFailed(error.localizedDescription)
        }
    }

    private struct SpotifyErrorEnvelope: Decodable {
        struct InnerError: Decodable {
            let status: Int?
            let message: String?
            let reason: String?
        }
        let error: InnerError
    }
}
