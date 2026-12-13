import Foundation
import Security
import Testing
import UIKit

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

struct ReadNotificationTests {
  @Test("should dismiss only numbered replies through each conversation's local read position")
  func localReads() throws {
    let arguments: NSDictionary = [
      "pairing": "phone",
      "reads": ["first": 9, "second": 4_294_967_297],
    ]
    let delivered = [
      reply("8"),
      reply("9"),
      reply("10"),
      reply("9", pairing: "other"),
      reply("9", kind: "waiting"),
      reply("4294967297", conversation: "second"),
      reply("4294967298", conversation: "second"),
      reply("1", conversation: "third"),
      reply(nil),
      reply("invalid"),
      reply("0"),
    ]

    let local = Runner.ReplyDismissal(arguments: arguments)
    let dismissal = try #require(local)

    let dismissed = delivered.filter { dismissal.matches($0) }
    #expect(dismissed == [reply("8"), reply("9"), reply("4294967297", conversation: "second")])
  }

  @MainActor
  @Test("should complete a silent read once after removing only replies through its message ID")
  func silentRead() throws {
    let delivered = [reply("19"), reply("20"), reply("21"), reply("19", kind: "waiting")]
    var remaining = delivered
    var finish: ((Bool) -> Void)?
    let handler = ReadNotificationHandler { dismissal, completion in
      remaining.removeAll { dismissal.matches($0) }
      finish = completion
    }
    var results: [UIBackgroundFetchResult] = []
    let read = reply("20", kind: "read")

    let handled = handler.application(.shared, didReceiveRemoteNotification: read) {
      results.append($0)
    }

    #expect(handled)
    #expect(results.isEmpty)
    #expect(remaining == [reply("21"), reply("19", kind: "waiting")])
    let complete = try #require(finish)
    complete(true)
    #expect(results == [.newData])
  }

  @MainActor
  @Test("should leave challenges, alerts and malformed read pushes to Firebase")
  func leaveOtherPushesToFirebase() {
    let handler = ReadNotificationHandler { _, _ in Issue.record("Unexpected dismissal") }
    let pushes = [
      ["push_request": "request", "binding": "binding", "challenge": "challenge"],
      reply("23"),
      reply("1", kind: "waiting"),
      reply(nil, kind: "read"),
      reply("-2", kind: "read"),
      reply("18446744073709551616", kind: "read"),
      reply("23", pairing: "", kind: "read"),
      reply("23", conversation: "", kind: "read"),
    ]

    for push in pushes {
      let handled = handler.application(.shared, didReceiveRemoteNotification: push) { _ in
        Issue.record("Unexpected completion")
      }
      #expect(!handled)
    }
  }

  private func reply(
    _ id: String?,
    pairing: String = "phone",
    conversation: String = "first",
    kind: String = "reply"
  ) -> [String: String] {
    var info = ["pairing": pairing, "conversation_id": conversation, "kind": kind]
    info["message_id"] = id
    return info
  }
}
