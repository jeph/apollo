import Flutter
import Foundation
import Photos
import UIKit
import UniformTypeIdentifiers

@MainActor
enum AttachmentChannel {
  private enum Method: String {
    case savePhoto
    case saveDownload
  }

  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "AttachmentChannel") else { return }
    let channel = FlutterMethodChannel(
      name: "apollo/attachments",
      binaryMessenger: registrar.messenger()
    )
    let picker = DownloadFolderPicker { registrar.viewController }
    let downloads = DownloadFolder(files: .default, defaults: .standard, choose: picker.choose)
    channel.setMethodCallHandler { call, result in
      guard let method = Method(rawValue: call.method) else {
        ApolloMethodNotImplemented(result)
        return
      }
      guard let file = AttachmentFile(arguments: call.arguments) else {
        result(FlutterError(code: "save_failed", message: "Invalid attachment", details: nil))
        return
      }
      Task { result(await save(file, method: method, downloads: downloads)) }
    }
  }

  private static func save(
    _ file: AttachmentFile,
    method: Method,
    downloads: DownloadFolder
  ) async -> Any {
    do {
      switch method {
      case .savePhoto:
        try await file.savePhoto(in: .shared())
        return true
      case .saveDownload:
        return try await downloads.save(file)
      }
    } catch {
      switch error {
      case PHPhotosError.userCancelled, CocoaError.userCancelled:
        return false
      case PHPhotosError.accessRestricted, PHPhotosError.accessUserDenied,
        CocoaError.fileReadNoPermission, CocoaError.fileWriteNoPermission:
        return FlutterError(code: "permission_denied", message: "Access denied", details: nil)
      default:
        return FlutterError(code: "save_failed", message: error.localizedDescription, details: nil)
      }
    }
  }
}

@MainActor
private final class DownloadFolderPicker: NSObject, UIDocumentPickerDelegate {
  private let presenter: () -> UIViewController?
  private var requests: [CheckedContinuation<URL?, Never>] = []

  init(presenter: @escaping () -> UIViewController?) {
    self.presenter = presenter
  }

  func choose() async throws -> URL? {
    guard let controller = presenter(), controller.viewIfLoaded?.window != nil,
      controller.presentedViewController == nil || !requests.isEmpty
    else { throw CocoaError(.fileWriteUnknown) }

    return await withCheckedContinuation { request in
      requests.append(request)
      guard requests.count == 1 else { return }
      let prompt = UIAlertController(
        title: "Choose your Downloads folder",
        message: "Select Downloads in Files. Apollo will use it for this and future downloads.",
        preferredStyle: .alert
      )
      prompt.addAction(
        UIAlertAction(title: "Cancel", style: .cancel) { _ in self.finish(nil) }
      )
      prompt.addAction(
        UIAlertAction(title: "Choose Folder", style: .default) { _ in
          let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
          picker.delegate = self
          picker.modalPresentationStyle = .fullScreen
          controller.present(picker, animated: true)
        }
      )
      controller.present(prompt, animated: true)
    }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    finish(urls.first)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  private func finish(_ folder: URL?) {
    for request in requests { request.resume(returning: folder) }
    requests.removeAll()
  }
}
