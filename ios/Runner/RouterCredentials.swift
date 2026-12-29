import Foundation
import Security

/// One generic password per PrefsStore secret. All calls run on the bridge's serial queue.
struct RouterCredentials {
  let service: String

  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
  }

  private func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  func readAll() throws -> [String: String] {
    var request = query
    request[kSecMatchLimit as String] = kSecMatchLimitAll
    request[kSecReturnAttributes as String] = true
    request[kSecReturnData as String] = true
    var items: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &items)
    if status == errSecItemNotFound { return [:] }
    try check(status)
    var secrets: [String: String] = [:]
    for item in items as? [[String: Any]] ?? [] {
      if let key = item[kSecAttrAccount as String] as? String,
         let data = item[kSecValueData as String] as? Data {
        secrets[key] = String(data: data, encoding: .utf8)
      }
    }
    return secrets
  }

  func write(_ value: String?, for key: String) throws {
    var request = query
    request[kSecAttrAccount as String] = key
    guard let value, !value.isEmpty else {
      let status = SecItemDelete(request as CFDictionary)
      if status != errSecItemNotFound { try check(status) }
      return
    }

    let attributes: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      request.merge(attributes) { _, new in new }
      try check(SecItemAdd(request as CFDictionary, nil))
    } else {
      try check(status)
    }
  }
}
