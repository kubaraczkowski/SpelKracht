import Foundation
import Security

/// Lightweight iOS Keychain helper for storing sensitive parent settings (Gemini API key & Parent PIN)
/// instead of plaintext UserDefaults.
public enum KeychainStore {
    public enum Key: String {
        case geminiAPIKey = "sk_gemini_api_key"
        case parentPIN = "sk_parent_pin"
    }

    public static let defaultParentPIN = "1234"

    @discardableResult
    public static func save(_ value: String, for key: Key) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConfig.keychainService,
            kSecAttrAccount as String: key.rawValue
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    public static func load(_ key: Key) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConfig.keychainService,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    @discardableResult
    public static func delete(_ key: Key) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConfig.keychainService,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    // MARK: - Domain Helpers (with one-time migration from legacy UserDefaults)

    public static func loadParentPIN() -> String {
        if let stored = load(.parentPIN), !stored.isEmpty {
            return stored
        }
        if let legacy = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.parentPIN), !legacy.isEmpty {
            save(legacy, for: .parentPIN)
            AppConfig.sharedDefaults.removeObject(forKey: AppConfig.SharedKey.parentPIN)
            return legacy
        }
        return defaultParentPIN
    }

    public static func saveParentPIN(_ pin: String) {
        save(pin, for: .parentPIN)
        AppConfig.sharedDefaults.removeObject(forKey: AppConfig.SharedKey.parentPIN)
    }

    public static var bundledGeminiAPIKey: String {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "GeminiAPIKey") as? String else {
            return ""
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("$(") {
            return ""
        }
        return trimmed
    }

    public static var hasBundledGeminiAPIKey: Bool {
        !bundledGeminiAPIKey.isEmpty
    }

    public static func loadKeychainGeminiAPIKey() -> String {
        if let stored = load(.geminiAPIKey), !stored.isEmpty {
            return stored
        }
        if let legacy = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.geminiAPIKey), !legacy.isEmpty {
            save(legacy, for: .geminiAPIKey)
            AppConfig.sharedDefaults.removeObject(forKey: AppConfig.SharedKey.geminiAPIKey)
            return legacy
        }
        return ""
    }

    public static func loadGeminiAPIKey() -> String {
        let override = loadKeychainGeminiAPIKey()
        if !override.isEmpty {
            return override
        }
        return bundledGeminiAPIKey
    }

    public static func saveGeminiAPIKey(_ apiKey: String) {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(.geminiAPIKey)
        } else {
            save(trimmed, for: .geminiAPIKey)
        }
        AppConfig.sharedDefaults.removeObject(forKey: AppConfig.SharedKey.geminiAPIKey)
    }
}
