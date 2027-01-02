import AppKit
import Vision

/// Finds the text in a picture. macOS can't do that in a virtual machine.
enum TextReader {
  struct Line: Equatable {
    let text: String
    /// Counted from the top left corner.
    let area: CGRect
  }

  /// The first reading after each update of macOS can take minutes, because macOS then compiles
  /// what it needs. Later ones take half a second.
  static func prepare() async {
    let word = NSImage(size: NSSize(width: 200, height: 50), flipped: false) { area in
      NSColor.white.setFill()
      area.fill()
      NSAttributedString(string: "Apollo").draw(at: NSPoint(x: 20, y: 20))
      return true
    }
    guard let picture = word.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    _ = try? await read(picture, size: word.size)
  }

  /// The lines are in reading order, for a picture that covers the given size.
  static func read(_ picture: CGImage, size: CGSize) async throws -> [Line] {
    var request = RecognizeTextRequest()
    request.automaticallyDetectsLanguage = true
    // It would also correct names and codes.
    request.usesLanguageCorrection = false
    return try await request.perform(on: picture).compactMap { line in
      guard let text = line.topCandidates(1).first?.string else { return nil }
      return Line(
        text: text, area: line.boundingBox.toImageCoordinates(size, origin: .upperLeft))
    }
  }
}
