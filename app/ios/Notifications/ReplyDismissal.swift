import Foundation
import UserNotifications

struct ReplyDismissal {
  typealias Completion = @MainActor (Bool) -> Void
  typealias Handler = (ReplyDismissal, @escaping Completion) -> Void

  enum Event {
    case read
    case replacement

    func kind(for conversation: String) -> String {
      switch self {
      case .read: return "read"
      case .replacement: return conversation == "inbox" ? "inbox" : "reply"
      }
    }
  }

  private let pairing: String
  private let reads: [String: Int]

  init?(arguments: Any?) {
    guard let arguments = arguments as? [String: Any],
      let pairing = arguments["pairing"] as? String, !pairing.isEmpty,
      let reads = arguments["reads"] as? [String: Int],
      !reads.isEmpty, reads.allSatisfy({ !$0.key.isEmpty && $0.value > 0 })
    else { return nil }
    self.pairing = pairing
    self.reads = reads
  }

  init?(_ event: Event, userInfo: [AnyHashable: Any]) {
    guard let pairing = userInfo["pairing"] as? String, !pairing.isEmpty,
      let conversation = userInfo["conversation_id"] as? String, !conversation.isEmpty,
      userInfo["kind"] as? String == event.kind(for: conversation),
      let id = Self.messageID(in: userInfo)
    else { return nil }
    let through = event == .read ? id : id - 1
    guard through > 0 else { return nil }
    self.pairing = pairing
    reads = [conversation: through]
  }

  func matches(_ userInfo: [AnyHashable: Any]) -> Bool {
    guard userInfo["pairing"] as? String == pairing,
      let conversation = userInfo["conversation_id"] as? String,
      let through = reads[conversation],
      userInfo["kind"] as? String == Event.replacement.kind(for: conversation),
      let id = Self.messageID(in: userInfo)
    else { return false }
    return id <= through
  }

  private static func messageID(in userInfo: [AnyHashable: Any]) -> Int? {
    guard let text = userInfo["message_id"] as? String,
      let id = Int(text), id > 0, !text.hasPrefix("+")
    else { return nil }
    return id
  }
}

extension UNUserNotificationCenter {
  static func dismissMatchingNotifications(
    _ dismissal: ReplyDismissal,
    completion: @escaping ReplyDismissal.Completion
  ) {
    current().getDeliveredNotifications { notifications in
      let identifiers = notifications.compactMap { notification -> String? in
        let request = notification.request
        return dismissal.matches(request.content.userInfo) ? request.identifier : nil
      }
      let removed = !identifiers.isEmpty
      if removed {
        current().removeDeliveredNotifications(withIdentifiers: identifiers)
      }
      DispatchQueue.main.async { completion(removed) }
    }
  }
}
