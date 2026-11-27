import Foundation

public protocol BackendAPIClientProtocol: Sendable {
    func checkHealth() async throws -> BackendHealthStatus
    func fetchCurrentUser() async throws -> BackendUser
    func send<Response: Decodable & Sendable>(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> Response
    func sendVoid(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws
    func sendRaw(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> Data
}

public extension BackendAPIClientProtocol {
    func send<Response: Decodable & Sendable>(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        requiresAuth: Bool = true
    ) async throws -> Response {
        try await send(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )
    }

    func sendVoid(
        path: String,
        method: HTTPMethod = .post,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        requiresAuth: Bool = true
    ) async throws {
        try await sendVoid(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )
    }

    func sendRaw(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        requiresAuth: Bool = true
    ) async throws -> Data {
        try await sendRaw(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )
    }
}

public final class BackendAPIClient: BackendAPIClientProtocol, Sendable {
    private let httpClient: any HTTPClientProtocol
    private let authManager: BackendAuthManager

    public init(
        httpClient: any HTTPClientProtocol,
        authManager: BackendAuthManager
    ) {
        self.httpClient = httpClient
        self.authManager = authManager
    }

    public func checkHealth() async throws -> BackendHealthStatus {
        try await send(path: "/health", method: .get, queryItems: [], body: nil, requiresAuth: false)
    }

    public func fetchCurrentUser() async throws -> BackendUser {
        struct MeResponse: Decodable, Sendable {
            let user: BackendUser
        }
        let response: MeResponse = try await send(
            path: "/v1/auth/me",
            method: .get,
            queryItems: [],
            body: nil,
            requiresAuth: true
        )
        return response.user
    }

    public func send<Response: Decodable & Sendable>(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> Response {
        let response = try await performRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )

        do {
            return try BackendJSONCoding.makeDecoder().decode(Response.self, from: response.body)
        } catch {
            throw BackendError.decodingFailed(error.localizedDescription)
        }
    }

    public func sendVoid(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws {
        _ = try await performRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )
    }

    public func sendRaw(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> Data {
        let response = try await performRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body,
            requiresAuth: requiresAuth
        )
        return response.body
    }

    private func performRequest(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> HTTPResponse {
        let server = try await authManager.resolvedServer()
        guard let baseURL = server.baseURL else {
            throw BackendError.unconfiguredServer
        }

        let url = try buildURL(baseURL: baseURL, path: path, queryItems: queryItems)
        var didRefreshToken = false

        while true {
            var headers: [String: String] = ["Accept": "application/json"]
            if body != nil {
                headers["Content-Type"] = "application/json"
            }

            if requiresAuth {
                let token = try await authManager.validAccessToken(forceRefresh: didRefreshToken)
                headers["Authorization"] = "Bearer \(token)"
            }

            let request = HTTPRequest(url: url, method: method, headers: headers, body: body)
            let response: HTTPResponse
            do {
                response = try await httpClient.send(request)
            } catch let error as BackendError {
                throw error
            } catch {
                throw BackendError.transportError(error.localizedDescription)
            }

            if response.statusCode == 401 && requiresAuth && !didRefreshToken {
                didRefreshToken = true
                continue
            }

            guard (200 ..< 300).contains(response.statusCode) else {
                throw BackendErrorDecoder.decode(response: response)
            }

            return response
        }
    }

    private func buildURL(baseURL: URL, path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard let endpointURL = BackendAuthManager.endpointURL(baseURL: baseURL, path: path) else {
            throw BackendError.invalidServerURL
        }
        guard !queryItems.isEmpty else {
            return endpointURL
        }
        guard var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else {
            throw BackendError.invalidServerURL
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            throw BackendError.invalidServerURL
        }
        return url
    }
}
