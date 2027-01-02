import AppKit
import Testing

@MainActor
struct ReceivedFilesTests {
  private let pasteboard = NSPasteboard.withUniqueName()
  private let picture = NSImage(size: NSSize(width: 2, height: 2), flipped: false) {
    NSColor.red.setFill()
    $0.fill()
    return true
  }

  @Test("should paste a copied file instead of its name")
  func file() {
    let url = URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")
    pasteboard.writeObjects([url as NSURL])
    pasteboard.setString("SystemVersion.plist", forType: .string)

    guard case .files([url]) = CopiedFiles(pasteboard) else {
      Issue.record("The file is missing")
      return
    }
  }

  @Test("should paste a copied picture as PNG")
  func copiedPicture() {
    pasteboard.writeObjects([picture])

    guard case .picture(let data) = CopiedFiles(pasteboard) else {
      Issue.record("The picture is missing")
      return
    }
    #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
  }

  @Test("should leave text alone that comes with a picture of itself")
  func text() {
    pasteboard.writeObjects([picture])
    pasteboard.setString("Total", forType: .string)

    #expect({ if case nil = CopiedFiles(pasteboard) { true } else { false } }())
  }
}
