import Foundation
import Photos
import UniformTypeIdentifiers

struct AttachmentFile: Sendable {
  private let source: URL
  private let name: String
  private let mimeType: String

  init?(arguments: Any?) {
    guard let arguments = arguments as? [String: String],
      let path = arguments["path"], !path.isEmpty,
      let name = arguments["name"], !name.isEmpty, name != ".", name != "..",
      !name.contains("/"), !name.contains("\0"),
      let mimeType = arguments["mimeType"]
    else { return nil }
    source = URL(fileURLWithPath: path, isDirectory: false)
    self.name = name
    self.mimeType = mimeType
  }

  func savePhoto(in library: PHPhotoLibrary) async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else {
      throw PHPhotosError(.accessUserDenied)
    }
    try await library.performChanges {
      let options = PHAssetResourceCreationOptions()
      options.originalFilename = name
      let type = UTType(mimeType: mimeType)
      if #available(iOS 26.0, *) {
        options.contentType = type
      } else {
        options.uniformTypeIdentifier = type?.identifier
      }
      PHAssetCreationRequest.forAsset().addResource(
        with: .photo,
        fileURL: source,
        options: options
      )
    }
  }

  func copy(to folder: URL, using files: FileManager) throws {
    var candidate = name
    var number = 0
    while true {
      let destination = folder.appendingPathComponent(candidate, isDirectory: false)
      do {
        try files.copyItem(at: source, to: destination)
        return
      } catch CocoaError.fileWriteFileExists {
        number += 1
        let stem = (name as NSString).deletingPathExtension
        candidate = "\(stem) (\(number))\(name.dropFirst(stem.count))"
      }
    }
  }
}
