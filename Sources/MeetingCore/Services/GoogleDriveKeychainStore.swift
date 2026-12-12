import Foundation
import Security

public protocol GoogleDriveTokenStoring: Sendable {
    func load() -> GoogleDriveTokens?
    func save(_ tokens: GoogleDriveTokens) throws
    func delete() throws
}

public final class GoogleDriveKeychainStore: GoogleDriveTokenStoring {
    private let service: String
    private let account: String

    public init(
        service: String = "com.quangnguyen.meeting-live-translator.gdrive",
        account: String = "oauth-tokens"
    ) {
        self.service = service
        self.account = account
    }

    public func load() -> GoogleDriveTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(GoogleDriveTokens.self, from: data)
    }

    public func save(_ tokens: GoogleDriveTokens) throws {
        let encoded = try JSONEncoder().encode(tokens)
        let matchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(matchQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = matchQuery
            addQuery[kSecValueData as String] = encoded
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw NSError(
                    domain: NSOSStatusErrorDomain,
                    code: Int(addStatus),
                    userInfo: [NSLocalizedDescriptionKey: "Keychain write failed (OSStatus \(addStatus))."]
                )
            }
        } else if updateStatus != errSecSuccess {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(updateStatus),
                userInfo: [NSLocalizedDescriptionKey: "Keychain update failed (OSStatus \(updateStatus))."]
            )
        }
    }

    public func delete() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Keychain delete failed (OSStatus \(status))."]
            )
        }
    }
}
