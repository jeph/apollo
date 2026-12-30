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
    var text =
      type.conforms(to: .url) ? try await loadLink(provider) : await loadString(provider)
    if text == nil { text = await loadArchivedString(provider, type: type) }
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ShareFailure.unreadable
    }
    return text
  }

  private func loadLink(_ provider: NSItemProvider) async throws -> String? {
    let url = await withCheckedContinuation { continuation in
      _ = provider.loadObject(ofClass: URL.self) { @Sendable url, _ in
        continuation.resume(returning: url)
      }
    }
    if url?.isFileURL == true { throw ShareFailure.unreadable }
    return url?.absoluteString
  }

  private func loadString(_ provider: NSItemProvider) async -> String? {
    await withCheckedContinuation { continuation in
      _ = provider.loadObject(ofClass: String.self) { @Sendable text, _ in
        continuation.resume(returning: text)
      }
    }
  }

  // Text from an app that still uses NSItemProvider(item:typeIdentifier:) arrives archived.
  private func loadArchivedString(_ provider: NSItemProvider, type: UTType) async -> String? {
    await withCheckedContinuation { continuation in
      provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { @Sendable data, _ in
        let text = data.flatMap {
          try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSString.self, from: $0)
        }
        continuation.resume(returning: text as String?)
      }
    }
  }
}

private struct FileRequest: Sendable {
  private static let unnamedPhoto = "Photo"

  let staging: SharePayloadStore.Staging
  let index: Int
  let remaining: Int
  let name: String?
  let type: UTType

  @MainActor
  func load(_ provider: NSItemProvider) async throws -> (SharePayload.File, Int) {
    try await withCheckedThrowingContinuation { continuation in
      let receive: @Sendable (URL?, Error?) -> Void = { url, error in
        guard error == nil, let url, url.isFileURL else {
          continuation.resume(throwing: ShareFailure.unreadable)
          return
        }
        continuation.resume(with: Result { try store(url) })
      }
      if type.conforms(to: .fileURL) {
        _ = provider.loadObject(ofClass: URL.self, completionHandler: receive)
      } else {
        provider.loadFileRepresentation(
          forTypeIdentifier: type.identifier, completionHandler: receive)
      }
    }
  }

  private func store(_ source: URL) throws -> (SharePayload.File, Int) {
    if let image = archivedImage(at: source) { return try write(image) }
    return try copy(from: source)
  }

  // A UIImage from an app that still uses NSItemProvider(item:typeIdentifier:) arrives archived.
  private func archivedImage(at source: URL) -> Data? {
    guard type.conforms(to: .image), imageType(of: source) == nil,
      let archive = try? Data(contentsOf: source)
    else { return nil }
    return try? NSKeyedUnarchiver.unarchivedObject(ofClass: UIImage.self, from: archive)?.pngData()
  }

  private func write(_ png: Data) throws -> (SharePayload.File, Int) {
    guard png.count <= remaining else { throw ShareFailure.tooLarge }
    let file = metadata(type: .png, original: name ?? Self.unnamedPhoto)
    try png.write(
      to: staging.temporary.appendingPathComponent(file.path), options: .completeFileProtection)
    return (file, png.count)
  }

  private func copy(from source: URL) throws -> (SharePayload.File, Int) {
    let scoped = source.startAccessingSecurityScopedResource()
    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
    let attributes = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard attributes.isRegularFile == true else { throw ShareFailure.unsupported }
    guard let size = attributes.fileSize, size > 0 else { throw ShareFailure.empty }
    guard size <= remaining else { throw ShareFailure.tooLarge }
    let isUnnamed = type == .image && source.pathExtension.isEmpty
    let sourceName = isUnnamed ? Self.unnamedPhoto : source.lastPathComponent
    let file = metadata(type: try resolveType(source), original: name ?? sourceName)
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
    if let detected = imageType(of: source) { return detected }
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

  private func imageType(of source: URL) -> UTType? {
    guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
      let identifier = CGImageSourceGetType(image), let detected = UTType(identifier as String),
      detected.conforms(to: .image)
    else { return nil }
    return detected
  }
}

extension SharePayloadStore {
  static func safeFilename(_ name: String, fallback: String) -> String {
    let component = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? ""
    let scalars = component.unicodeScalars.filter {
      !CharacterSet.controlCharacters.contains($0) && $0 != ":"
    }
    let cleaned = String(String.UnicodeScalarView(scalars))
      .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    return cleaned.isEmpty || cleaned.utf8.count > 255 ? fallback : cleaned
  }
}
