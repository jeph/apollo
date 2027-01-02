import AppKit

/// Files that were dragged here or copied. Dragged ones may still have to be written by the app
/// they come from, like a photo from Photos.
struct ReceivedFiles {
  static let types: [NSPasteboard.PasteboardType] =
    [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { .init(rawValue: $0) }

  private let urls: [URL]
  private let promised: [AsyncStream<URL>]

  init(_ pasteboard: NSPasteboard) {
    urls = pasteboard.fileURLs
    guard urls.isEmpty,
      let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self])
        as? [NSFilePromiseReceiver],
      let folder = try? FileManager.default.url(
        for: .itemReplacementDirectory, in: .userDomainMask,
        appropriateFor: FileManager.default.temporaryDirectory, create: true)
    else {
      promised = []
      return
    }
    promised = promises.map { promise in
      let (files, file) = AsyncStream.makeStream(of: URL.self)
      promise.receivePromisedFiles(atDestination: folder, operationQueue: OperationQueue()) {
        if $1 == nil { file.yield($0) }
        file.finish()
      }
      return files
    }
  }

  func all() async -> [URL] {
    var all = urls
    for files in promised {
      for await file in files { all.append(file) }
    }
    return all
  }
}

enum CopiedFiles {
  case files([URL])
  case picture(Data)

  /// Nil when text is what the user most likely copied. Office apps add a picture of it, and Finder
  /// adds the names of the files.
  init?(_ pasteboard: NSPasteboard) {
    let urls = pasteboard.fileURLs
    if !urls.isEmpty {
      self = .files(urls)
      return
    }
    guard pasteboard.availableType(from: [.string]) == nil,
      let type = pasteboard.availableType(from: [.png, .tiff]),
      let data = pasteboard.data(forType: type),
      let picture = type == .png
        ? data : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    else { return nil }
    self = .picture(picture)
  }
}

extension URL {
  var encoded: [String: Any] {
    let isFolder = (try? resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    return ["path": path, "folder": isFolder]
  }
}

extension NSPasteboard {
  fileprivate var fileURLs: [URL] {
    readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }
}
