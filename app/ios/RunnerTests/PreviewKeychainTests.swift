import Foundation
import Security
import Testing
import UserNotifications

struct PreviewKeychainTests {
  @Test("should deliver a preview from the shared Keychain until the pairing is erased")
  func decryptFromKeychain() throws {
    let vector = try PreviewVector.load()
    let group = try #require(
      Bundle.main.object(forInfoDictionaryKey: "ApolloPreviewGroup") as? String)
    let account = UUID().uuidString
    let identity: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrAccessGroup: group,
      kSecAttrService: group,
      kSecAttrAccount: account,
    ]
    var item = identity
    item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    item[kSecValueData] = Data(vector.key.base64EncodedString().utf8)
    try #require(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
    defer { SecItemDelete(identity as CFDictionary) }

    let content = UNMutableNotificationContent()
    content.title = "Hermes"
    content.body = "New reply"
    content.userInfo = [
      "preview": vector.preview, "conversation_id": vector.conversationID, "kind": vector.kind,
    ]
    let request = UNNotificationRequest(identifier: account, content: content, trigger: nil)
    let reader = PreviewKeychain(account: account)
    let service = NotificationService(readKey: reader.read)
    var received: UNNotificationContent?
    service.didReceive(request) { received = $0 }
    #expect(received?.body == vector.body)
    #expect(received?.title == vector.title)

    try #require(SecItemDelete(identity as CFDictionary) == errSecSuccess)
    service.didReceive(request) { received = $0 }
    #expect(received?.body == "New reply")
    #expect(received?.title == "Hermes")
  }
}
