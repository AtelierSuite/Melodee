import Foundation
import Security

enum MCPToken {

    private static let service = "com.tsubuzaki.Melodee.mcp"
    private static let account = "MCPServerAuthToken"

    private static var baseQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
    }

    static func loadOrCreate() throws -> String {
        var result: CFTypeRef?
        // Without a provisioning profile, reading the data protection keychain finds nothing instead of failing
        let status = perform(retryingOn: [errSecMissingEntitlement, errSecItemNotFound]) { query in
            var query = query
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            return SecItemCopyMatching(query as CFDictionary, &result)
        }
        if status == errSecSuccess, let data = result as? Data,
           let token = String(data: data, encoding: .utf8), !token.isEmpty {
            return token
        }
        guard status == errSecSuccess || status == errSecItemNotFound else { throw keychainError(status) }
        return try regenerate()
    }

    static func regenerate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let randomStatus = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard randomStatus == errSecSuccess else { throw keychainError(randomStatus) }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        let data = Data(token.utf8)
        let status = perform(retryingOn: [errSecMissingEntitlement]) { query in
            let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
            guard status == errSecItemNotFound else { return status }
            var query = query
            query[kSecValueData] = data
            query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw keychainError(status) }
        return token
    }

    /// Falls back to the login keychain in builds that can't use the data protection keychain.
    private static func perform(
        retryingOn retriedStatuses: Set<OSStatus>,
        _ operation: ([CFString: Any]) -> OSStatus
    ) -> OSStatus {
        var query = baseQuery
        query[kSecUseDataProtectionKeychain] = true
        let status = operation(query)
        return retriedStatuses.contains(status) ? operation(baseQuery) : status
    }

    private static func keychainError(_ status: OSStatus) -> NSError {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? String(status)
        return NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: message])
    }
}
