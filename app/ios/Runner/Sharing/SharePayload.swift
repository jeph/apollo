import Foundation

struct SharePayload: Codable, Equatable, Sendable {
  struct File: Codable, Equatable, Sendable {
    let path: String
    let name: String
    let mimeType: String
  }

  let text: String?
  let files: [File]
  var question: String?
  var conversationId: String?

  var arguments: [String: Any] {
    var values: [String: Any] = [
      "files": files.map { ["path": $0.path, "name": $0.name, "mimeType": $0.mimeType] }
    ]
    values["text"] = text
    values["question"] = question
    values["conversationId"] = conversationId
    return values
  }
}

struct ShareDestination: Codable, Equatable, Identifiable, Sendable {
  let id: String
  let title: String
  let preview: String
  let draft: Bool
}

struct ShareLimits: Sendable {
  let maxBytes: Int
  let maxCount: Int

  static let standard = ShareLimits(maxBytes: 128 * 1024 * 1024, maxCount: 25)

  func validate(count: Int, bytes: Int) throws {
    guard count <= maxCount else { throw ShareFailure.tooManyFiles(maxCount) }
    guard bytes <= maxBytes else { throw ShareFailure.tooLarge }
  }
}

enum ShareFailure: LocalizedError, Equatable {
  case tooManyFiles(Int)
  case tooLarge
  case empty
  case unsupported
  case unreadable
  case destinationUnavailable

  var errorDescription: String? {
    switch self {
    case .tooManyFiles(let count): return "Share up to \(count) files at a time."
    case .tooLarge: return "Shared files must total 128 MiB or less."
    case .empty: return "This item is empty. Choose another item to share."
    case .unsupported: return "Choose a link, selected text, an image or a PDF."
    case .unreadable: return "Apollo couldn’t read this share. Try sharing it again."
    case .destinationUnavailable: return "This conversation is unavailable. Choose another chat."
    }
  }
}

struct SharePayloadStore: Sendable {
  private let directory: URL?

  init(container: URL?) {
    directory = container?.appendingPathComponent("PendingShares", isDirectory: true)
  }

  static var appGroup: Self {
    let group = Bundle.main.object(forInfoDictionaryKey: "ApolloShareGroup") as? String
    return Self(
      container: group.flatMap {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
      })
  }

  private func root() throws -> URL {
    guard var directory else { throw CocoaError(.fileNoSuchFile) }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete])
    var attributes = URLResourceValues()
    attributes.isExcludedFromBackup = true
    try directory.setResourceValues(attributes)
    return directory
  }

  func saveDestinations(_ destinations: [ShareDestination]) throws {
    let url = try root().appendingPathComponent("destinations.json")
    try JSONEncoder().encode(destinations).write(
      to: url, options: [.atomic, .completeFileProtection])
  }

  func destinations() throws -> [ShareDestination] {
    let url = try root().appendingPathComponent("destinations.json")
    do {
      return try JSONDecoder().decode([ShareDestination].self, from: Data(contentsOf: url))
    } catch CocoaError.fileReadNoSuchFile {
      return []
    }
  }

  func clear() throws {
    guard let directory else { throw CocoaError(.fileNoSuchFile) }
    do {
      try FileManager.default.removeItem(at: directory)
    } catch CocoaError.fileNoSuchFile {
      return
    }
  }

  func beginShare() throws -> Staging {
    let directory = try root()
    let identifier = UUID().uuidString
    let temporary = directory.appendingPathComponent(".\(identifier).tmp", isDirectory: true)
    try FileManager.default.createDirectory(
      at: temporary, withIntermediateDirectories: false,
      attributes: [.protectionKey: FileProtectionType.complete])
    return Staging(
      temporary: temporary,
      destination: directory.appendingPathComponent(identifier, isDirectory: true))
  }

  func pending() throws -> [URL] {
    let entries = try FileManager.default.contentsOfDirectory(
      at: root(), includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey])
    var pending: [(url: URL, date: Date)] = []
    for entry in entries {
      let attributes = try entry.resourceValues(forKeys: [
        .isDirectoryKey, .contentModificationDateKey,
      ])
      guard attributes.isDirectory == true else { continue }
      let date = attributes.contentModificationDate ?? .distantPast
      if entry.pathExtension == "tmp" {
        if date.timeIntervalSinceNow < -86_400 { try FileManager.default.removeItem(at: entry) }
      } else if UUID(uuidString: entry.lastPathComponent) != nil {
        pending.append((entry, date))
      }
    }
    return pending.sorted { $0.date < $1.date }.map(\.url)
  }

  static func read(_ directory: URL, limits: ShareLimits) throws -> SharePayload {
    let data = try Data(contentsOf: directory.appendingPathComponent("payload.json"))
    let payload = try JSONDecoder().decode(SharePayload.self, from: data)
    guard !payload.files.isEmpty || payload.text?.isEmpty == false else { throw ShareFailure.empty }
    var total = 0
    let files = try payload.files.map { file in
      let path = URL(fileURLWithPath: file.path).lastPathComponent
      let url = directory.appendingPathComponent(path, isDirectory: false)
      let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard attributes.isRegularFile == true, let size = attributes.fileSize, size > 0 else {
        throw ShareFailure.unreadable
      }
      total += size
      try limits.validate(count: payload.files.count, bytes: total)
      return SharePayload.File(path: url.path, name: file.name, mimeType: file.mimeType)
    }
    return SharePayload(
      text: payload.text, files: files, question: payload.question,
      conversationId: payload.conversationId)
  }

  struct Staging: Sendable {
    let temporary: URL
    let destination: URL

    func publish(_ payload: SharePayload) throws {
      let manifest = temporary.appendingPathComponent("payload.json")
      try JSONEncoder().encode(payload).write(to: manifest, options: .completeFileProtection)
      try FileManager.default.moveItem(at: temporary, to: destination)
    }

    func discard() {
      try? FileManager.default.removeItem(at: temporary)
    }
  }
}
