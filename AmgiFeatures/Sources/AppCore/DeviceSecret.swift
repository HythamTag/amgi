//
//  DeviceSecret.swift
//  AppCore
//

package import Foundation
import Security

/// Words that nobody else may read. They stay in the keychain of this device.
package struct DeviceSecret: Sendable {
    private let service: String
    private let account: String

    package init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    package var data: Data? {
        var found: CFTypeRef?
        let wanted = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard unsafe SecItemCopyMatching(wanted as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package func save(_ secret: Data?) -> Bool {
        guard let secret else { return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary)) }
        let data = [kSecValueData as String: secret]
        // In place, so that a failure does not lose the old one.
        let update = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        guard update == errSecItemNotFound else { return update == errSecSuccess }
        let new = query.merging(data) { $1 }
            .merging([kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
