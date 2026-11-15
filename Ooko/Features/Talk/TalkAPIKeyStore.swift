import Foundation
import Security

/// Cloud voice API keys for Talk.
///
/// A parent pastes a key in Settings and it is kept in this phone's Keychain.
/// Keys are never compiled into a build that leaves the developer's machine:
/// only Debug builds fall back to `.env.local` (through the generated
/// `Secrets`), and `scripts/sync-secrets.sh` writes empty keys for Release.
struct TalkAPIKeyStore {
    static let shared = TalkAPIKeyStore(service: "com.gsv.ooko.talk-api-keys")

    let service: String

    /// The key Talk should use right now: the saved one, or in Debug builds
    /// the developer's `.env.local` key. Empty when there is none.
    func key(for provider: TalkModelSettings.LiveProvider) -> String {
        if let saved = savedKey(for: provider) { return saved }
        return Self.developerKey(for: provider)
    }

    /// Only what a parent saved on this phone.
    func savedKey(for provider: TalkModelSettings.LiveProvider) -> String? {
        var query = baseQuery(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8)
        else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Saves (or replaces) the key. An empty key removes it.
    @discardableResult
    func save(_ key: String, for provider: TalkModelSettings.LiveProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        remove(for: provider)
        guard !trimmed.isEmpty else { return true }

        var item = baseQuery(for: provider)
        item[kSecValueData as String] = Data(trimmed.utf8)
        // Readable after the first unlock so Talk works under Guided Access;
        // never synced or restored to another device.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func remove(for provider: TalkModelSettings.LiveProvider) {
        SecItemDelete(baseQuery(for: provider) as CFDictionary)
    }

    /// True when a Debug build is using the developer's `.env.local` key.
    func isUsingDeveloperKey(for provider: TalkModelSettings.LiveProvider) -> Bool {
        savedKey(for: provider) == nil && !Self.developerKey(for: provider).isEmpty
    }

    private func baseQuery(for provider: TalkModelSettings.LiveProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.keyName,
        ]
    }

    private static func developerKey(for provider: TalkModelSettings.LiveProvider) -> String {
        #if DEBUG
        let key = switch provider {
        case .gemini: Secrets.geminiAPIKey
        case .openAI: Secrets.openAIAPIKey
        case .xAI: Secrets.xaiAPIKey
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
        #else
        return ""
        #endif
    }
}
