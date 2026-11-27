import Foundation

public enum BackendServerSource: String, Sendable, Equatable {
    case keychainOverride
    case buildDefault
    case unconfigured
}

public struct ResolvedBackendServer: Sendable, Equatable {
    public let baseURL: URL?
    public let source: BackendServerSource
    public let keychainOverrideURL: String?
    public let buildDefaultURL: String?

    public init(
        baseURL: URL?,
        source: BackendServerSource,
        keychainOverrideURL: String?,
        buildDefaultURL: String?
    ) {
        self.baseURL = baseURL
        self.source = source
        self.keychainOverrideURL = keychainOverrideURL
        self.buildDefaultURL = buildDefaultURL
    }

    public var isConfigured: Bool {
        baseURL != nil
    }
}

public struct BackendAuthTokens: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let tokenType: String
    public let expiresAt: Date

    public init(
        accessToken: String,
        refreshToken: String,
        tokenType: String = "Bearer",
        expiresAt: Date
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.tokenType = tokenType
        self.expiresAt = expiresAt
    }

    public func isExpiringSoon(within leewaySeconds: TimeInterval = 60, now: Date = .now) -> Bool {
        expiresAt.timeIntervalSince(now) <= leewaySeconds
    }
}

public struct BackendUser: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let email: String?
    public let displayName: String?
    public let hasPassword: Bool
    public let hasAppleSignIn: Bool
    public let createdAt: Date?
    public let updatedAt: Date?

    public init(
        id: String,
        email: String? = nil,
        displayName: String? = nil,
        hasPassword: Bool = false,
        hasAppleSignIn: Bool = false,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.email = email
        self.displayName = displayName
        self.hasPassword = hasPassword
        self.hasAppleSignIn = hasAppleSignIn
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var bestDisplayName: String {
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return displayName
        }
        if let email, !email.isEmpty {
            return email
        }
        return "Neoify 用户"
    }
}

public struct BackendAuthTokenPayload: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String
    public let tokenType: String
    public let expiresIn: Int

    public init(accessToken: String, refreshToken: String, tokenType: String = "Bearer", expiresIn: Int) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.tokenType = tokenType
        self.expiresIn = expiresIn
    }
}

public struct BackendAuthResponse: Codable, Sendable, Equatable {
    public let user: BackendUser
    public let tokens: BackendAuthTokenPayload

    public init(user: BackendUser, tokens: BackendAuthTokenPayload) {
        self.user = user
        self.tokens = tokens
    }
}

public struct BackendHealthStatus: Codable, Sendable, Equatable {
    public let status: String
    public let service: String?
    public let version: String?
    public let appleSignInEnabled: Bool?

    public init(
        status: String,
        service: String? = nil,
        version: String? = nil,
        appleSignInEnabled: Bool? = nil
    ) {
        self.status = status
        self.service = service
        self.version = version
        self.appleSignInEnabled = appleSignInEnabled
    }

    public var isHealthy: Bool {
        status.lowercased() == "ok"
    }
}

public enum BackendError: Error, Sendable, Equatable, LocalizedError {
    case unconfiguredServer
    case invalidServerURL
    case unauthenticated
    case invalidCredentials(String)
    case emailAlreadyExists
    case appleSignInUnavailable(String)
    case tokenRefreshFailed(String)
    case rateLimited(retryAfterSeconds: TimeInterval)
    case serverError(statusCode: Int, code: String?, message: String)
    case decodingFailed(String)
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .unconfiguredServer:
            return "尚未配置 Neoify 后端服务地址。"
        case .invalidServerURL:
            return "后端地址格式无效，请输入完整的 http:// 或 https:// 地址。"
        case .unauthenticated:
            return "尚未登录 Neoify 账号。"
        case .invalidCredentials(let message):
            return message.isEmpty ? "邮箱或密码不正确。" : message
        case .emailAlreadyExists:
            return "该邮箱已被注册，请直接登录。"
        case .appleSignInUnavailable(let message):
            return message.isEmpty ? "当前后端未开启 Sign in with Apple。" : message
        case .tokenRefreshFailed(let detail):
            return "登录态已过期，请重新登录（\(detail)）。"
        case .rateLimited(let retryAfter):
            return "请求过于频繁，请在 \(max(1, Int(retryAfter.rounded(.up)))) 秒后重试。"
        case .serverError(_, _, let message):
            return message
        case .decodingFailed(let detail):
            return "后端数据解析失败：\(detail)"
        case .transportError(let detail):
            return "无法连接到后端服务：\(detail)"
        }
    }
}

enum BackendJSONCoding {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractionalFormatter = ISO8601DateFormatter()
            fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractionalFormatter.date(from: raw) {
                return date
            }
            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            if let date = standardFormatter.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date string: \(raw)"
            )
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
