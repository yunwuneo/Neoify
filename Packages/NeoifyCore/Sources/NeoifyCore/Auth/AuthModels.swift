import Foundation

public enum SpotifyOAuthConfiguration {
    public static let redirectURI = "neoify://callback"
    public static let callbackScheme = "neoify"
    public static let callbackHost = "callback"
    public static let authorizeBaseURL = URL(string: "https://accounts.spotify.com/authorize")!
    public static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!

    public static let requiredScopes: [String] = [
        "user-read-private",
        "user-read-playback-state",
        "user-modify-playback-state",
        "user-read-currently-playing",
        "user-read-recently-played",
        "playlist-read-private",
        "playlist-read-collaborative",
        "playlist-modify-public",
        "playlist-modify-private",
        "user-library-read",
        "user-library-modify"
    ]
}

public struct AuthTokens: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let tokenType: String
    public let expiresAt: Date
    public let scope: String?

    public init(
        accessToken: String,
        refreshToken: String,
        tokenType: String = "Bearer",
        expiresAt: Date,
        scope: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.tokenType = tokenType
        self.expiresAt = expiresAt
        self.scope = scope
    }

    public func isExpiringSoon(within leeway: TimeInterval = 60, now: Date = .now) -> Bool {
        expiresAt.timeIntervalSince(now) <= leeway
    }
}

public struct PKCEChallenge: Sendable, Equatable {
    public let codeVerifier: String
    public let codeChallenge: String
    public let state: String

    public init(codeVerifier: String, codeChallenge: String, state: String) {
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
        self.state = state
    }
}

public struct AuthorizationRequest: Sendable, Equatable {
    public let url: URL
    public let pkce: PKCEChallenge
    public let clientID: String

    public init(url: URL, pkce: PKCEChallenge, clientID: String) {
        self.url = url
        self.pkce = pkce
        self.clientID = clientID
    }
}

public enum ClientIDSource: String, Sendable, Equatable {
    case keychainOverride
    case buildDefault
    case unconfigured
}

public struct ResolvedClientID: Sendable, Equatable {
    public let clientID: String?
    public let source: ClientIDSource
    public let keychainOverrideValue: String?
    public let buildDefaultValue: String?

    public var isConfigured: Bool {
        clientID != nil
    }

    public var hasBuildDefault: Bool {
        buildDefaultValue != nil
    }

    public init(
        clientID: String?,
        source: ClientIDSource,
        keychainOverrideValue: String?,
        buildDefaultValue: String?
    ) {
        self.clientID = clientID
        self.source = source
        self.keychainOverrideValue = keychainOverrideValue
        self.buildDefaultValue = buildDefaultValue
    }
}
