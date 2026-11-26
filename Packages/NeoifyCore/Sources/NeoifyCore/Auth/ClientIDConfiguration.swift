import Foundation

public struct ClientIDConfiguration: Sendable {
    public static let infoPlistKey = "SPOTIFY_DEFAULT_CLIENT_ID"

    private let keychain: any KeychainStoring
    private let buildDefaultProvider: @Sendable () -> String?

    public init(
        keychain: any KeychainStoring,
        buildDefaultProvider: @escaping @Sendable () -> String? = {
            Bundle.main.object(forInfoDictionaryKey: ClientIDConfiguration.infoPlistKey) as? String
        }
    ) {
        self.keychain = keychain
        self.buildDefaultProvider = buildDefaultProvider
    }

    public func resolve() throws -> ResolvedClientID {
        let overrideValue = Self.normalizedClientID(try keychain.readString(for: .userClientID))
        let buildDefault = Self.normalizedClientID(buildDefaultProvider())

        if let overrideValue {
            return ResolvedClientID(
                clientID: overrideValue,
                source: .keychainOverride,
                keychainOverrideValue: overrideValue,
                buildDefaultValue: buildDefault
            )
        }

        if let buildDefault {
            return ResolvedClientID(
                clientID: buildDefault,
                source: .buildDefault,
                keychainOverrideValue: nil,
                buildDefaultValue: buildDefault
            )
        }

        return ResolvedClientID(
            clientID: nil,
            source: .unconfigured,
            keychainOverrideValue: nil,
            buildDefaultValue: nil
        )
    }

    public func saveOverride(_ rawClientID: String) throws -> ResolvedClientID {
        guard let normalized = Self.normalizedClientID(rawClientID),
              Self.isValidClientIDFormat(normalized) else {
            throw SpotifyError.invalidClientID
        }
        try keychain.writeString(normalized, for: .userClientID)
        return try resolve()
    }

    public func clearOverride() throws -> ResolvedClientID {
        try keychain.deleteValue(for: .userClientID)
        return try resolve()
    }

    public static func normalizedClientID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("$(") && trimmed.hasSuffix(")") {
            return nil
        }
        return trimmed
    }

    public static func isValidClientIDFormat(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics
        guard value.count >= 16, value.count <= 128 else { return false }
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
