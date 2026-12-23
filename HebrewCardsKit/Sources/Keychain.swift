import Foundation
import Security

/// API-ключ хранится только здесь.
public enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.tyrex.hebrewcards.apikey.openrouter"]
    }

    public static var apiKey: String? {
        var query = query
        query[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Ключ OpenRouter из LLMTranslate: у приложений одна команда, а группа Keychain переводчика
    /// указана в entitlements. Только чтение, записи переводчика не меняются.
    public static var translatorKey: String? {
        let list: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(list as CFDictionary, &result) == errSecSuccess, let items = result as? [[String: Any]] else { return nil }
        for item in items {
            guard let service = item[kSecAttrService as String] as? String, service.hasPrefix("com.tyrex.llmtranslate.apikey.") else { continue }
            var one: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
            one[kSecReturnData as String] = true
            var value: AnyObject?
            guard SecItemCopyMatching(one as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { continue }
            let key = String(decoding: data, as: UTF8.self)
            if key.hasPrefix("sk-or-") { return key }
        }
        return nil
    }

    /// Пустая строка удаляет ключ.
    @discardableResult
    public static func setKey(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return true }
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        // Ответ приходит и при заблокированном экране, поэтому AfterFirstUnlock.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
