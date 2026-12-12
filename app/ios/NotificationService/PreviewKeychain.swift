import Foundation
import Security

struct PreviewKeychain {
  private let group: String?
  private let account: String

  init(
    group: String? = Bundle.main.object(forInfoDictionaryKey: "ApolloPreviewGroup") as? String,
    account: String = "apollo.v1.preview_key"
  ) {
    self.group = group
    self.account = account
  }

  func read() -> Data? {
    guard let group, !group.isEmpty else { return nil }
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrAccessGroup: group,
      kSecAttrService: group,
      kSecAttrAccount: account,
      kSecMatchLimit: kSecMatchLimitOne,
      kSecReturnData: true,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let encoded = item as? Data,
          let value = String(data: encoded, encoding: .utf8) else {
      return nil
    }
    let base64 = value.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    guard let key = Data(base64Encoded: base64), key.count == 32 else { return nil }
    return key
  }
}
