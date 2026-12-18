import Flutter
import Foundation

@MainActor
final class SharePayloadBridge {
  private let store: SharePayloadStore
  private let channel: FlutterMethodChannel
  private var update: Task<Void, Never>?
  private let drain: ShareDrain

  init(store: SharePayloadStore, messenger: FlutterBinaryMessenger) {
    self.store = store
    let channel = FlutterMethodChannel(name: "apollo/share", binaryMessenger: messenger)
    self.channel = channel
    drain = ShareDrain(store: store) { arguments in
      await withCheckedContinuation { continuation in
        channel.invokeMethod("shared", arguments: arguments) { response in
          continuation.resume(returning: response as? Bool == true)
        }
      }
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        ApolloMethodNotImplemented(result)
        return
      }
      self.handle(call, result: result)
    }
  }

  func drainPending() { drain.resume() }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "ready":
      guard let values = call.arguments as? [String: Int],
        let bytes = values["maxBytes"], let count = values["maxCount"], bytes > 0, count > 0
      else {
        result(
          FlutterError(code: "invalid_arguments", message: "Invalid share limits", details: nil))
        return
      }
      result(nil)
      drain.ready(ShareLimits(maxBytes: bytes, maxCount: count))
    case "destinations":
      guard let values = call.arguments as? [[String: Any]],
        let destinations = try? values.map(ShareDestination.init(arguments:))
      else {
        result(
          FlutterError(code: "invalid_arguments", message: "Invalid conversations", details: nil))
        return
      }
      persist(result) { [store] in try store.saveDestinations(destinations) }
    case "clear":
      drain.stop()
      persist(result) { [store] in try store.clear() }
    default:
      ApolloMethodNotImplemented(result)
    }
  }

  private func persist(
    _ result: @escaping FlutterResult, action: @escaping @Sendable () throws -> Void
  ) {
    update = Task { [update] in
      await update?.value
      do {
        try await Task.detached(operation: action).value
        result(nil)
      } catch {
        result(FlutterError(code: "storage_error", message: "Couldn’t update shares", details: nil))
      }
    }
  }
}

extension ShareDestination {
  fileprivate init(arguments: [String: Any]) throws {
    guard let id = arguments["id"] as? String, !id.isEmpty,
      let title = arguments["title"] as? String, let preview = arguments["preview"] as? String,
      let draft = arguments["draft"] as? Bool
    else { throw ShareFailure.destinationUnavailable }
    self.init(id: id, title: title, preview: preview, draft: draft)
  }
}

@MainActor
final class ShareDrain {
  private let store: SharePayloadStore
  private let deliver: @MainActor ([String: Any]) async -> Bool
  private var limits: ShareLimits?
  private var worker: Task<Void, Never>?
  private var requested = false

  init(store: SharePayloadStore, deliver: @escaping @MainActor ([String: Any]) async -> Bool) {
    self.store = store
    self.deliver = deliver
  }

  func ready(_ limits: ShareLimits) {
    self.limits = limits
    resume()
  }

  func stop() {
    limits = nil
    worker?.cancel()
    worker = nil
    requested = false
  }

  @discardableResult
  func resume() -> Task<Void, Never>? {
    guard let limits else { return nil }
    requested = true
    if let worker { return worker }
    let task = Task {
      defer { if !Task.isCancelled { worker = nil } }
      do {
        while requested {
          requested = false
          let pending = try await Task.detached { [store] in try store.pending() }.value
          for url in pending {
            try Task.checkCancellation()
            let arguments = try await arguments(for: url, limits: limits)
            try Task.checkCancellation()
            guard await deliver(arguments) else { return }
            try Task.checkCancellation()
            try await Task.detached { try FileManager.default.removeItem(at: url) }.value
          }
        }
      } catch is CancellationError {
        return
      } catch {
        if !Task.isCancelled {
          _ = await deliver(["files": [], "error": "Couldn’t update pending shares."])
        }
      }
    }
    worker = task
    return task
  }

  private func arguments(for url: URL, limits: ShareLimits) async throws -> [String: Any] {
    do {
      let payload = try await Task.detached { try SharePayloadStore.read(url, limits: limits) }
        .value
      return payload.arguments
    } catch CocoaError.fileReadNoPermission {
      throw CocoaError(.fileReadNoPermission)
    } catch {
      return ["files": [], "error": (error as? ShareFailure ?? .unreadable).localizedDescription]
    }
  }
}
