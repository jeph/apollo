import AppKit

extension CGImage {
  /// As a full-screen film that doesn't allow pictures.
  var isBlack: Bool {
    let (columns, rows) = (64, 40)
    var pixels = [UInt8](repeating: 0, count: columns * rows)
    return pixels.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
          bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.interpolationQuality = .high
      context.draw(self, in: CGRect(x: 0, y: 0, width: columns, height: rows))
      return bytes.allSatisfy { $0 == 0 }
    }
  }

  /// In the best quality that fits.
  func jpeg(maxBytes: Int) -> Data? {
    let picture = NSBitmapImageRep(cgImage: self)
    return [0.9, 0.75, 0.6, 0.45, 0.3, 0.15].lazy
      .compactMap { picture.representation(using: .jpeg, properties: [.compressionFactor: $0]) }
      .first { $0.count <= maxBytes }
  }
}
