import Foundation
import Security

public enum KeychainKey: String, Sendable {
    case authTokens = "neoify.auth.tokens"
    case userClientID = "neoify.config.user_client_id"
    case backendTokens = "neoify.backend.tokens"
    case backendBaseURL = "neoify.backend.base_url"
}

public protocol KeychainStoring: Sendable {
    func readData(for key: String) throws -> Data?
    func writeData(_ data: Data, for key: String) throws
    func deleteValue(for key: String) throws
    func migrateToSharedAccessGroupIfNeeded(for key: String)
}

public extension KeychainStoring {
    func migrateToSharedAccessGroupIfNeeded(for key: String) {}

    func readString(for key: KeychainKey) throws -> String? {
        guard let data = try readData(for: key.rawValue) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func writeString(_ value: String, for key: KeychainKey) throws {
        try writeData(Data(value.utf8), for: key.rawValue)
    }

    func readCodable<T: Decodable>(_ type: T.Type, for key: KeychainKey) throws -> T? {
        guard let data = try readData(for: key.rawValue) else { return nil }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func writeCodable<T: Encodable>(_ value: T, for key: KeychainKey) throws {
        let data = try JSONEncoder().encode(value)
        try writeData(data, for: key.rawValue)
    }

    func deleteValue(for key: KeychainKey) throws {
        try deleteValue(for: key.rawValue)
    }
}

public enum KeychainError: Error, Sendable, Equatable, LocalizedError {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain operation failed with status \(status)."
        }
    }
}

public final class SystemKeychainStore: KeychainStoring, Sendable {
    public let service: String
    public let accessGroup: String?

    public init(
        service: String = "com.neo.neoify.keychain",
        accessGroup: String? = NeoifySharedIdentifiers.resolvedKeychainAccessGroup()
    ) {
        self.service = service
        if let accessGroup, !accessGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.accessGroup = accessGroup
        } else {
            self.accessGroup = nil
        }
    }

    public func readData(for key: String) throws -> Data? {
        if let accessGroup {
            let statusAndData = copyMatching(key: key, accessGroup: accessGroup)
            switch statusAndData.status {
            case errSecSuccess:
                return statusAndData.data
            case errSecItemNotFound, errSecMissingEntitlement:
                // Fall back to default app-local keychain item (migration & unsigned simulator support).
                break
            default:
                throw KeychainError.unexpectedStatus(statusAndData.status)
            }
        }

        let fallback = copyMatching(key: key, accessGroup: nil)
        switch fallback.status {
        case errSecSuccess:
            return fallback.data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(fallback.status)
        }
    }

    public func writeData(_ data: Data, for key: String) throws {
        if let accessGroup {
            let status = upsert(data: data, key: key, accessGroup: accessGroup)
            if status == errSecSuccess {
                return
            }
            if status != errSecMissingEntitlement {
                throw KeychainError.unexpectedStatus(status)
            }
        }

        let fallbackStatus = upsert(data: data, key: key, accessGroup: nil)
        guard fallbackStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(fallbackStatus)
        }
    }

    public func deleteValue(for key: String) throws {
        if let accessGroup {
            let status = deleteItem(key: key, accessGroup: accessGroup)
            guard status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement else {
                throw KeychainError.unexpectedStatus(status)
            }
        }

        let fallbackStatus = deleteItem(key: key, accessGroup: nil)
        guard fallbackStatus == errSecSuccess || fallbackStatus == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(fallbackStatus)
        }
    }

    /// Migrates legacy app-private Keychain items (created before WidgetKit shared access groups were added)
    /// into the app's primary shared keychain access group so Widget extensions can read OAuth credentials.
    public func migrateToSharedAccessGroupIfNeeded(for key: String) {
        var query = baseQuery(key: key, accessGroup: nil)
        query[kSecReturnAttributes] = true
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let dict = result as? [CFString: Any],
              let data = dict[kSecValueData] as? Data else {
            return
        }

        let currentGroup = dict[kSecAttrAccessGroup] as? String ?? ""
        if currentGroup.hasSuffix(".shared") {
            return
        }

        // Remove legacy item from its old private group and add fresh so iOS/macOS assigns it
        // to the first entry in `keychain-access-groups` (`$(AppIdentifierPrefix)$(BUNDLE_ID_PREFIX).shared`).
        var deleteQuery = baseQuery(key: key, accessGroup: currentGroup.isEmpty ? nil : currentGroup)
        if deleteQuery[kSecAttrAccessGroup] == nil {
            deleteQuery = baseQuery(key: key, accessGroup: nil)
        }
        _ = SecItemDelete(deleteQuery as CFDictionary)

        var addQuery = baseQuery(key: key, accessGroup: accessGroup)
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus != errSecSuccess && accessGroup != nil {
            var fallbackAdd = baseQuery(key: key, accessGroup: nil)
            fallbackAdd[kSecValueData] = data
            fallbackAdd[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(fallbackAdd as CFDictionary, nil)
        }
    }

    private func baseQuery(key: String, accessGroup: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup] = accessGroup
        }
        return query
    }

    private func copyMatching(key: String, accessGroup: String?) -> (status: OSStatus, data: Data?) {
        var query = baseQuery(key: key, accessGroup: accessGroup)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    private func upsert(data: Data, key: String, accessGroup: String?) -> OSStatus {
        let query = baseQuery(key: key, accessGroup: accessGroup)
        let updateAttributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil)
        }

        return updateStatus
    }

    private func deleteItem(key: String, accessGroup: String?) -> OSStatus {
        let query = baseQuery(key: key, accessGroup: accessGroup)
        return SecItemDelete(query as CFDictionary)
    }
}

public final class InMemoryKeychainStore: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init(initialValues: [String: Data] = [:]) {
        self.storage = initialValues
    }

    public func readData(for key: String) throws -> Data? {
        lock.withLock { storage[key] }
    }

    public func writeData(_ data: Data, for key: String) throws {
        lock.withLock { storage[key] = data }
    }

    public func deleteValue(for key: String) throws {
        lock.withLock { _ = storage.removeValue(forKey: key) }
    }
}
