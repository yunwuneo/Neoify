import Foundation

public struct BackendConfiguration: Sendable {
    public static let infoPlistKey = "NEOIFY_BACKEND_DEFAULT_URL"

    private let keychain: any KeychainStoring
    private let buildDefaultProvider: @Sendable () -> String?

    public init(
        keychain: any KeychainStoring,
        buildDefaultProvider: @escaping @Sendable () -> String? = {
            Bundle.main.object(forInfoDictionaryKey: BackendConfiguration.infoPlistKey) as? String
        }
    ) {
        self.keychain = keychain
        self.buildDefaultProvider = buildDefaultProvider
    }

    public func resolve() throws -> ResolvedBackendServer {
        let overrideRaw = try keychain.readString(for: .backendBaseURL)
        let overrideURL = Self.normalizedURL(overrideRaw)
        let buildDefaultURL = Self.normalizedURL(buildDefaultProvider())

        if let overrideURL {
            return ResolvedBackendServer(
                baseURL: overrideURL,
                source: .keychainOverride,
                keychainOverrideURL: overrideURL.absoluteString,
                buildDefaultURL: buildDefaultURL?.absoluteString
            )
        }

        if let buildDefaultURL {
            return ResolvedBackendServer(
                baseURL: buildDefaultURL,
                source: .buildDefault,
                keychainOverrideURL: nil,
                buildDefaultURL: buildDefaultURL.absoluteString
            )
        }

        return ResolvedBackendServer(
            baseURL: nil,
            source: .unconfigured,
            keychainOverrideURL: nil,
            buildDefaultURL: nil
        )
    }

    public func saveServerURLOverride(_ rawURL: String) throws -> ResolvedBackendServer {
        guard let normalized = Self.normalizedURL(rawURL) else {
            throw BackendError.invalidServerURL
        }
        try keychain.writeString(normalized.absoluteString, for: .backendBaseURL)
        return try resolve()
    }

    public func clearServerURLOverride() throws -> ResolvedBackendServer {
        try keychain.deleteValue(for: .backendBaseURL)
        return try resolve()
    }

    public static func normalizedURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("$(") && trimmed.hasSuffix(")") {
            return nil
        }

        while trimmed.hasSuffix("/") && trimmed.count > 1 {
            trimmed.removeLast()
        }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }

        return components.url
    }
}
