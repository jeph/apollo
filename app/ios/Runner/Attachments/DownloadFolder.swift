import Foundation

actor DownloadFolder {
  private let bookmarkKey = "apollo.downloadFolder"
  private let files: FileManager
  private let defaults: UserDefaults
  private let choose: @MainActor () async throws -> URL?

  init(
    files: FileManager,
    defaults: UserDefaults,
    choose: @escaping @MainActor () async throws -> URL?
  ) {
    self.files = files
    self.defaults = defaults
    self.choose = choose
  }

  func save(_ file: AttachmentFile) async throws -> Bool {
    if let bookmark = defaults.data(forKey: bookmarkKey) {
      if try save(file, using: bookmark) { return true }
      defaults.removeObject(forKey: bookmarkKey)
    }
    guard let folder = try await choose() else { return false }
    try save(file, to: folder, updateBookmark: true)
    return true
  }

  private func save(_ file: AttachmentFile, using bookmark: Data) throws -> Bool {
    var stale = false
    guard
      let folder = try? URL(
        resolvingBookmarkData: bookmark,
        options: [.withoutUI, .withoutImplicitStartAccessing],
        bookmarkDataIsStale: &stale
      )
    else { return false }
    do {
      try save(file, to: folder, updateBookmark: stale)
      return true
    } catch let error as CocoaError {
      switch error.code {
      case .fileReadNoPermission, .fileWriteNoPermission, .fileWriteVolumeReadOnly,
        .fileNoSuchFile, .fileReadNoSuchFile:
        return false
      default:
        throw error
      }
    }
  }

  private func save(_ file: AttachmentFile, to folder: URL, updateBookmark: Bool) throws {
    guard folder.startAccessingSecurityScopedResource() else {
      throw CocoaError(.fileWriteNoPermission)
    }
    defer { folder.stopAccessingSecurityScopedResource() }
    let bookmark = updateBookmark ? try folder.bookmarkData(options: .minimalBookmark) : nil
    var coordinationError: NSError?
    var copyError: Error?
    NSFileCoordinator().coordinate(writingItemAt: folder, error: &coordinationError) { directory in
      do {
        try file.copy(to: directory, using: files)
      } catch {
        copyError = error
      }
    }
    if let coordinationError { throw coordinationError }
    if let copyError { throw copyError }
    if let bookmark { defaults.set(bookmark, forKey: bookmarkKey) }
  }
}
