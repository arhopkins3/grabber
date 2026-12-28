import Foundation
import Security

/// The TMDB key, kept in the login Keychain rather than in Grabber's own files.
enum KeyStore {
    private static var query: [CFString: Any] {[
        kSecClass: kSecClassGenericPassword, kSecAttrService: "Grabber TMDB key", kSecAttrAccount: "tmdb",
    ]}

    static func read() -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String?) -> Bool {
        let removed = SecItemDelete(query as CFDictionary)
        guard let key else { return removed == errSecSuccess || removed == errSecItemNotFound }
        return SecItemAdd(query.merging([kSecValueData: Data(key.utf8), kSecAttrLabel: "Grabber TMDB key"]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
