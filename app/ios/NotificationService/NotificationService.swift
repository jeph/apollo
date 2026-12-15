import Foundation
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
  private let readKey: () -> Data?
  private let dismiss: ReplyDismissal.Handler
  private let lock = NSLock()

  private struct Delivery {
    let request: UNNotificationRequest
    let handler: (UNNotificationContent) -> Void
  }

  private var pending: Delivery?

  override convenience init() {
    self.init(readKey: PreviewKeychain().read)
  }

  init(
    dismiss: @escaping ReplyDismissal.Handler = UNUserNotificationCenter
      .dismissMatchingNotifications,
    readKey: @escaping () -> Data?
  ) {
    self.dismiss = dismiss
    self.readKey = readKey
    super.init()
  }

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    lock.withLock { pending = Delivery(request: request, handler: contentHandler) }
    let original = request.content
    guard let older = ReplyDismissal(.replacement, userInfo: original.userInfo) else {
      finish(request, with: preview(for: original))
      return
    }

    // Decrypt during the lookup, but deliver only after older alerts have been removed.
    let replacement = DispatchGroup()
    replacement.enter()
    dismiss(older) { _ in replacement.leave() }
    let content = preview(for: original)
    replacement.notify(queue: .main) { self.finish(request, with: content) }
  }

  private func preview(for original: UNNotificationContent) -> UNNotificationContent? {
    let info = original.userInfo
    guard let envelope = info["preview"] as? String,
      let conversationID = info["conversation_id"] as? String,
      let kind = info["kind"] as? String,
      let key = readKey(),
      let preview = PreviewDecoder().decode(
        envelope,
        key: key,
        conversationID: conversationID,
        kind: kind
      ),
      let content = original.mutableCopy() as? UNMutableNotificationContent
    else { return nil }

    content.title = preview.title
    content.body = preview.body
    return content
  }

  override func serviceExtensionTimeWillExpire() {
    finish()
  }

  private func finish(
    _ request: UNNotificationRequest? = nil,
    with content: UNNotificationContent? = nil
  ) {
    let delivery = lock.withLock { () -> Delivery? in
      if let request, pending?.request !== request { return nil }
      defer { pending = nil }
      return pending
    }
    guard let delivery else { return }
    delivery.handler(content ?? delivery.request.content)
  }
}
