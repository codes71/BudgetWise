import Foundation
import Security

/// Session tokens stay in this device's Keychain. No passwords are persisted.
enum KeychainVault {
    private static var service: String { (Bundle.main.bundleIdentifier ?? "app.budgetwise.ios") + ".sessions" }
    static func read<T: Decodable>(_ type: T.Type, key: String) throws -> T? {
        var query = base(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw VaultError.status(status) }
        return try JSONDecoder().decode(type, from: data)
    }
    static func write<T: Encodable>(_ value: T, key: String) throws {
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(base(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = base(key)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw VaultError.status(added) }
        } else if status != errSecSuccess { throw VaultError.status(status) }
    }
    static func remove(key: String) throws {
        let status = SecItemDelete(base(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.status(status) }
    }
    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }
    private enum VaultError: LocalizedError {
        case status(OSStatus)
        var errorDescription: String? { "Secure storage is unavailable. Unlock your iPhone and try again." }
    }
}
