import Foundation
import Security
import Testing

@testable import Runner

struct RunnerTests {
  @Test("should exclude the database and preferences directories from backups on launch")
  func excludePersistentData() throws {
    let files = FileManager.default
    let documents = try files.url(
      for: .documentDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )
    let library = try files.url(
      for: .libraryDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )

    let documentValues = try documents.resourceValues(forKeys: [.isExcludedFromBackupKey])
    let libraryValues = try library.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(documentValues.isExcludedFromBackup == true)
    #expect(libraryValues.isExcludedFromBackup == true)
  }

  @MainActor
  @Test("should keep existing credentials readable only on this device across launches")
  func protectExistingCredentials() throws {
    let service = UUID().uuidString
    let identity: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: "device_secret",
    ]
    let secret = Data(UUID().uuidString.utf8)
    var item = identity
    item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
    item[kSecValueData] = secret
    try #require(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
    defer { SecItemDelete(identity as CFDictionary) }

    AppDelegate.makeCredentialsDeviceOnly(service: service)
    AppDelegate.makeCredentialsDeviceOnly(service: service)

    var query = identity
    query[kSecReturnAttributes] = true
    query[kSecReturnData] = true
    var result: CFTypeRef?
    try #require(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
    let stored = try #require(result as? [CFString: Any])
    #expect(stored[kSecValueData] as? Data == secret)
    let accessibility = stored[kSecAttrAccessible] as? String
    #expect(accessibility == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
  }
}
