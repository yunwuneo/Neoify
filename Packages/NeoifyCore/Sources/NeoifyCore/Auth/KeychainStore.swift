import Foundation
import Security

public enum KeychainKey: String, Sendable {
    case authTokens = "neoify.auth.tokens"
    case userClientID = "neoify.config.user_client_id"
}

public protocol KeychainStoring: Sendable {
    func readData(for key: String) throws -> Data?
    func writeData(_ data: Data, for key: String) throws
    func deleteValue(for key: String) throws
}

public extension KeychainStoring {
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

    public init(service: String = "com.neo.neoify.keychain") {
        self.service = service
    }

    public func readData(for key: String) throws -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func writeData(_ data: Data, for key: String) throws {
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key
        ]

        let updateAttributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
            return
        }

        throw KeychainError.unexpectedStatus(updateStatus)
    }

    public func deleteValue(for key: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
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
