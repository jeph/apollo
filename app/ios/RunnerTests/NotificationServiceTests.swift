import Foundation
import Testing
import UserNotifications

struct NotificationServiceTests {
  @Test("should replace only the alert title and body and ignore expiration after delivery")
  func deliversPreviewOnce() throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector)
    let service = NotificationService { vector.key }
    var deliveries: [UNNotificationContent] = []

    service.didReceive(request) { deliveries.append($0) }
    service.serviceExtensionTimeWillExpire()

    #expect(deliveries.count == 1)
    let content = try #require(deliveries.first)
    #expect(content.title == vector.title)
    #expect(content.body == vector.body)
    #expect(content.userInfo as NSDictionary == request.content.userInfo as NSDictionary)
    #expect(content.sound == request.content.sound)
    #expect(content.badge == request.content.badge)
    #expect(content.threadIdentifier == request.content.threadIdentifier)
    #expect(content.categoryIdentifier == request.content.categoryIdentifier)
    #expect(request.content.title == "Hermes")
    #expect(request.content.body == "New reply")
  }

  @Test(
    "should keep the original alert when a preview input is missing",
    arguments: ["preview", "conversation_id", "kind"]
  )
  func missingInput(field: String) throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector) { $0[field] = nil }
    let service = NotificationService { vector.key }

    #expect(deliver(request, using: service) == [request.content])
  }

  @Test("should keep the original alert when the key is unavailable")
  func missingKey() throws {
    let request = makeRequest(try PreviewVector.load())
    let service = NotificationService { nil }

    #expect(deliver(request, using: service) == [request.content])
  }

  @Test("should keep the original alert when the encrypted preview has been altered")
  func tamperedPreview() throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector) { $0["preview"] = "A" + vector.preview.dropFirst() }
    let service = NotificationService { vector.key }

    #expect(deliver(request, using: service) == [request.content])
  }

  @Test(
    "should keep the original alert when the preview belongs to another conversation or kind",
    arguments: ["conversation_id": "other", "kind": "waiting"]
  )
  func changedRouting(field: String, value: String) throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector) { $0[field] = value }
    let service = NotificationService { vector.key }

    #expect(deliver(request, using: service) == [request.content])
  }

  @Test("should deliver the original alert once when time expires during key access")
  func expirationDuringKeyRead() throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector)
    weak var expiringService: NotificationService?
    let service = NotificationService {
      expiringService?.serviceExtensionTimeWillExpire()
      return vector.key
    }
    expiringService = service

    #expect(deliver(request, using: service) == [request.content])
  }

  @MainActor
  @Test(
    "should replace only older delivered alerts even without a preview key",
    arguments: ["reply": "chat", "inbox": "inbox"]
  )
  func replaceOlderAlerts(kind: String, conversation: String) async throws {
    let request = makeRequest(try PreviewVector.load()) {
      $0["kind"] = kind
      $0["conversation_id"] = conversation
      $0["pairing"] = "phone"
      $0["message_id"] = "30"
    }
    var remaining = ["29", "30", "31"]
    let service = NotificationService(
      dismiss: { dismissal, completion in
        remaining.removeAll { id in
          var info = request.content.userInfo
          info["message_id"] = id
          return dismissal.matches(info)
        }
        completion(true)
      },
      readKey: { nil }
    )

    var deliveries: [UNNotificationContent] = []
    await withCheckedContinuation { continuation in
      service.didReceive(request) { content in
        deliveries.append(content)
        continuation.resume()
      }
    }

    #expect(deliveries == [request.content])
    #expect(remaining == ["30", "31"])
  }

  @Test(
    "should deliver alerts with mismatched routing without replacing other alerts",
    arguments: ["reply": "inbox", "inbox": "chat"]
  )
  func mismatchedRouting(kind: String, conversation: String) throws {
    let request = makeRequest(try PreviewVector.load()) {
      $0["kind"] = kind
      $0["conversation_id"] = conversation
      $0["pairing"] = "phone"
      $0["message_id"] = "30"
    }
    let service = NotificationService(
      dismiss: { _, _ in Issue.record("Unexpected dismissal") },
      readKey: { nil }
    )

    #expect(deliver(request, using: service) == [request.content])
  }

  @MainActor
  @Test("should not deliver twice if the extension expires during reply replacement")
  func expirationDuringReplacement() async throws {
    let vector = try PreviewVector.load()
    let request = makeRequest(vector) {
      $0["pairing"] = "phone"
      $0["message_id"] = "30"
    }
    var finish: ReplyDismissal.Completion?
    let service = NotificationService(
      dismiss: { _, completion in finish = completion },
      readKey: { vector.key }
    )
    var deliveries: [UNNotificationContent] = []
    service.didReceive(request) { deliveries.append($0) }
    let complete = try #require(finish)

    service.serviceExtensionTimeWillExpire()
    complete(true)
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }

    #expect(deliveries == [request.content])
  }

  @MainActor
  @Test("should keep an expired reply's late dismissal from completing the next request")
  func lateDismissal() async throws {
    let vector = try PreviewVector.load()
    let first = makeRequest(vector) {
      $0["pairing"] = "phone"
      $0["message_id"] = "30"
    }
    let second = makeRequest(vector) {
      $0["pairing"] = "phone"
      $0["message_id"] = "31"
    }
    var finish: ReplyDismissal.Completion?
    let service = NotificationService(
      dismiss: { _, completion in finish = completion },
      readKey: { vector.key }
    )
    var deliveries: [UNNotificationContent] = []
    service.didReceive(first) { deliveries.append($0) }
    let firstDismissal = try #require(finish)
    service.serviceExtensionTimeWillExpire()
    service.didReceive(second) { deliveries.append($0) }
    let secondDismissal = try #require(finish)

    firstDismissal(true)
    secondDismissal(true)
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }

    #expect(deliveries.map { $0.userInfo["message_id"] as? String } == ["30", "31"])
    #expect(deliveries.map(\.body) == [first.content.body, vector.body])
  }

  private func deliver(
    _ request: UNNotificationRequest,
    using service: NotificationService
  ) -> [UNNotificationContent] {
    var deliveries: [UNNotificationContent] = []
    service.didReceive(request) { deliveries.append($0) }
    return deliveries
  }

  private func makeRequest(
    _ vector: PreviewVector,
    edit: ((inout [AnyHashable: Any]) -> Void)? = nil
  ) -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = "Hermes"
    content.body = "New reply"
    content.sound = .default
    content.badge = 3
    content.threadIdentifier = "thread"
    content.categoryIdentifier = "messages"
    content.userInfo = [
      "conversation_id": vector.conversationID,
      "kind": vector.kind,
      "preview": vector.preview,
      "tag": "collapse-id",
      "aps": [
        "alert": ["title": content.title, "body": content.body],
        "mutable-content": 1,
        "sound": "default",
      ],
    ]
    edit?(&content.userInfo)
    return UNNotificationRequest(identifier: "reply", content: content, trigger: nil)
  }
}
