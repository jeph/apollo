import CoreGraphics
import Flutter
import Foundation
import ImageIO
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
      if call.method == "pdfPage" {
        guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String, let index = args["index"] as? Int,
          let extent = args["extent"] as? Int
        else {
          result(nil)
          return
        }
        Task {
          let page = await Task.detached { renderPage(path, index: index, extent: extent) }.value
          guard let (data, count) = page else {
            result(nil)
            return
          }
          result(["bytes": FlutterStandardTypedData(bytes: data), "count": count])
        }
        return
      }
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

  nonisolated private static func renderPage(
    _ path: String,
    index: Int,
    extent: Int
  ) -> (Data, Int)? {
    guard let file = CGPDFDocument(URL(fileURLWithPath: path) as CFURL),
      let page = file.page(at: index + 1)
    else { return nil }
    let bounds = page.getBoxRect(.cropBox)
    let longest = max(bounds.width, bounds.height)
    guard longest.isFinite, longest > 0 else { return nil }
    let scale = CGFloat(extent) / longest
    let rotated = page.rotationAngle % 180 != 0
    let width = Int((rotated ? bounds.height : bounds.width) * scale)
    let height = Int((rotated ? bounds.width : bounds.height) * scale)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )
    else { return nil }
    let frame = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(frame)
    context.concatenate(
      page.getDrawingTransform(.cropBox, rect: frame, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(page)
    let data = NSMutableData()
    guard let image = context.makeImage(),
      let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { return nil }
    return (data as Data, file.numberOfPages)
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
