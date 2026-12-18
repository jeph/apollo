import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

@MainActor
struct SharePayloadBuilder {
  let staging: SharePayloadStore.Staging
  var limits = ShareLimits.standard

  func build(from items: [Any]) async throws -> SharePayload {
    var parts: [String] = []
    var files: [SharePayload.File] = []
    var bytes = 0
    for item in items {
      guard let item = item as? NSExtensionItem else { throw ShareFailure.unsupported }
      if let text = item.attributedContentText?.string, !text.isEmpty { parts.append(text) }
      let attachments = item.attachments ?? []
      guard !attachments.isEmpty || item.attributedContentText?.string.isEmpty == false else {
        throw ShareFailure.empty
      }
      for provider in attachments {
        try Task.checkCancellation()
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        let media = types.first { $0.conforms(to: .image) || $0.conforms(to: .pdf) }
        let link = types.first { $0.conforms(to: .url) }
        if let type = media ?? types.first(where: { $0.conforms(to: .fileURL) }) {
          try limits.validate(count: files.count + 1, bytes: bytes)
          let request = FileRequest(
            staging: staging, index: files.count, remaining: limits.maxBytes - bytes,
            name: provider.suggestedName, type: type)
          let (file, size) = try await request.load(provider)
          files.append(file)
          bytes += size
        } else if let type = link ?? types.first(where: { $0.conforms(to: .plainText) }) {
          let text = try await loadText(provider, type: type)
          if text != item.attributedContentText?.string { parts.append(text) }
        } else {
          throw ShareFailure.unsupported
        }
      }
    }
    guard !parts.isEmpty || !files.isEmpty else { throw ShareFailure.empty }
    return SharePayload(text: parts.isEmpty ? nil : parts.joined(separator: "\n"), files: files)
  }

  private func loadText(_ provider: NSItemProvider, type: UTType) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { @Sendable item, error in
        let value: String?
        if let url = item as? URL {
          value = url.isFileURL ? nil : url.absoluteString
        } else if let data = item as? Data {
          value = String(data: data, encoding: type == .utf16PlainText ? .utf16 : .utf8)
        } else {
          value = item as? String
        }
        guard error == nil, let value,
          !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
          continuation.resume(throwing: ShareFailure.unreadable)
          return
        }
        continuation.resume(returning: value)
      }
    }
  }
}

private struct FileRequest: Sendable {
  let staging: SharePayloadStore.Staging
  let index: Int
  let remaining: Int
  let name: String?
  let type: UTType

  @MainActor
  func load(_ provider: NSItemProvider) async throws -> (SharePayload.File, Int) {
    if type == .image { return try await loadImage(provider) }
    return try await withCheckedThrowingContinuation { continuation in
      let receive: @Sendable (URL?, Error?) -> Void = { url, error in
        guard error == nil, let url, url.isFileURL else {
          continuation.resume(throwing: ShareFailure.unreadable)
          return
        }
        continuation.resume(with: Result { try copy(from: url) })
      }
      if type.conforms(to: .fileURL) {
        let fileURL = type.identifier
        provider.loadItem(forTypeIdentifier: fileURL, options: nil) { @Sendable item, error in
          receive(item as? URL, error)
        }
      } else {
        provider.loadFileRepresentation(
          forTypeIdentifier: type.identifier, completionHandler: receive)
      }
    }
  }

  @MainActor
  private func loadImage(_ provider: NSItemProvider) async throws -> (SharePayload.File, Int) {
    try await withCheckedThrowingContinuation { continuation in
      provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { @Sendable item, error in
        if let url = item as? URL, url.isFileURL {
          continuation.resume(with: Result { try copy(from: url) })
          return
        }
        guard error == nil, let data = (item as? Data) ?? (item as? UIImage)?.pngData() else {
          continuation.resume(throwing: ShareFailure.unreadable)
          return
        }
        continuation.resume(with: Result { try storeImage(data) })
      }
    }
  }

  private func storeImage(_ data: Data) throws -> (SharePayload.File, Int) {
    guard data.count <= remaining else { throw ShareFailure.tooLarge }
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let identifier = CGImageSourceGetType(source), let image = UTType(identifier as String),
      image.conforms(to: .image)
    else { throw ShareFailure.unsupported }
    let file = metadata(type: image, original: name ?? "Photo")
    try data.write(
      to: staging.temporary.appendingPathComponent(file.path), options: .completeFileProtection)
    return (file, data.count)
  }

  private func copy(from source: URL) throws -> (SharePayload.File, Int) {
    let scoped = source.startAccessingSecurityScopedResource()
    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
    let attributes = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard attributes.isRegularFile == true else { throw ShareFailure.unsupported }
    guard let size = attributes.fileSize, size > 0 else { throw ShareFailure.empty }
    guard size <= remaining else { throw ShareFailure.tooLarge }
    let file = metadata(type: try resolveType(source), original: name ?? source.lastPathComponent)
    let destination = staging.temporary.appendingPathComponent(file.path)
    try FileManager.default.copyItem(at: source, to: destination)
    try FileManager.default.setAttributes(
      [.protectionKey: FileProtectionType.complete], ofItemAtPath: destination.path)
    return (file, size)
  }

  private func metadata(type contentType: UTType, original: String) -> SharePayload.File {
    let suffix = contentType.preferredFilenameExtension ?? "bin"
    let fileName = original as NSString
    let current = UTType(filenameExtension: fileName.pathExtension)
    let corrected =
      current == contentType ? original : "\(fileName.deletingPathExtension).\(suffix)"
    let filename = SharePayloadStore.safeFilename(
      corrected, fallback: "item-\(index + 1).\(suffix)")
    return SharePayload.File(
      path: "\(index).\(suffix)", name: filename,
      mimeType: contentType.preferredMIMEType ?? "application/octet-stream")
  }

  private func resolveType(_ source: URL) throws -> UTType {
    if type == .pdf { return .pdf }
    let image = CGImageSourceCreateWithURL(source as CFURL, nil)
    let detected = image.flatMap { CGImageSourceGetType($0) }.flatMap { UTType($0 as String) }
    if let detected, detected.conforms(to: .image) { return detected }
    let options = [
      type, UTType(filenameExtension: source.pathExtension),
      name.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) },
    ]
    guard
      let resolved = options.compactMap({ $0 }).first(where: {
        ($0.conforms(to: .image) || $0.conforms(to: .pdf)) && $0.preferredMIMEType != nil
      })
    else { throw ShareFailure.unsupported }
    return resolved
  }
}

extension SharePayloadStore {
  static func safeFilename(_ name: String?, fallback: String) -> String {
    let component = name?.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? ""
    let scalars = component.unicodeScalars.filter {
      !CharacterSet.controlCharacters.contains($0) && $0 != ":"
    }
    let cleaned = String(String.UnicodeScalarView(scalars))
      .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    return cleaned.isEmpty || cleaned.utf8.count > 255 ? fallback : cleaned
  }
}
