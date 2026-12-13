import Foundation
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
  private let readKey: () -> Data?
  private let dismiss: ReplyDismissal.Handler
  private let lock = NSLock()
  private var pending: (original: UNNotificationContent, handler: (UNNotificationContent) -> Void)?

  override convenience init() {
    self.init(readKey: PreviewKeychain().read)
  }

  init(
    dismiss: @escaping ReplyDismissal.Handler = UNUserNotificationCenter.current().dismissReplies,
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
    let original = request.content
    lock.withLock { pending = (original, contentHandler) }

    let content = preview(for: original)
    guard let older = ReplyDismissal(.reply, userInfo: original.userInfo) else {
      finish(with: content)
      return
    }
    dismiss(older) { _ in self.finish(with: content) }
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

  private func finish(with content: UNNotificationContent? = nil) {
    let delivery = lock.withLock {
      defer { pending = nil }
      return pending
    }
    guard let delivery else { return }
    delivery.handler(content ?? delivery.original)
  }
}
