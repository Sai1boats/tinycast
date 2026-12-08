import Foundation
import Security

struct RemoteSyncTokenStore: Sendable {
    private let service: String
    private let account = "sync-token"

    init(bundleIdentifier: String) {
        service = bundleIdentifier + ".remote-sync"
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false
        ]
    }

    @concurrent func read(scope: String) async throws -> String? {
        var lookup = query
        lookup[kSecAttrGeneric as String] = Data(scope.utf8)
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return token
    }

    @concurrent func save(_ token: String, scope: String) async throws {
        let values: [String: Any] = [
            kSecValueData as String: Data(token.utf8), kSecAttrGeneric as String: Data(scope.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    @concurrent func delete() async throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
