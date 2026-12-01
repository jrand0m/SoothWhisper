import Foundation
import Security

/// Optional Hugging Face access token, kept in the macOS Keychain (never in preferences or logs).
public enum TokenStore {
    private static let service = "com.github.jrand0m.SoothWhisper"
    private static let account = "huggingface-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Keychain value, else the `HF_TOKEN` environment variable, else nil.
    public static func read() -> String? {
        if let t = stored(), !t.isEmpty { return t }
        let env = ProcessInfo.processInfo.environment["HF_TOKEN"]
        return (env?.isEmpty ?? true) ? nil : env
    }

    public static func stored() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    public static func save(_ token: String) -> Bool {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return remove() }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(t.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    public static func remove() -> Bool {
        let s = SecItemDelete(query as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound
    }
}
