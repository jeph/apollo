import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import Runner

@MainActor
struct SharePayloadTests {
  private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString)
  private var store: SharePayloadStore { SharePayloadStore(container: directory) }

  @Test("should keep the original selection and question separate in the chosen conversation")
  func selectedConversation() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let payload = SharePayload(
      text: "Selected text", files: [], question: "Translate?", conversationId: "abc")
    try share.publish(payload)
    let read = try SharePayloadStore.read(share.destination, limits: .standard)
    let expected: NSDictionary = [
      "files": [], "text": "Selected text", "question": "Translate?", "conversationId": "abc",
    ]
    #expect(read.arguments as NSDictionary == expected)
  }

  @Test("should leave incoming shares queued when a new account has no recent conversations")
  func emptySnapshot() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    try share.publish(SharePayload(text: "Selection", files: []))
    try store.saveDestinations([])
    #expect(try store.pending() == [share.destination])
  }

  @Test("should remove chat previews, prepared files and queued shares when unpaired")
  func clearShares() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let staged = try store.beginShare()
    try share.publish(SharePayload(text: "Selection", files: []))
    let destinations = [ShareDestination(id: "c", title: "Lunch", preview: "Friday", draft: true)]
    try store.saveDestinations(destinations)
    #expect(try store.destinations() == destinations)

    try store.clear()

    #expect(try store.destinations() == [])
    #expect(try store.pending() == [])
    #expect(!FileManager.default.fileExists(atPath: staged.temporary.path))
  }

  @Test("should retain files until acknowledgement and deliver later shares on resume")
  func delivery() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let url = share.destination.appendingPathComponent("item.pdf")
    try Data("pdf".utf8).write(to: share.temporary.appendingPathComponent("item.pdf"))
    let file = SharePayload.File(path: url.path, name: "item.pdf", mimeType: "application/pdf")
    try share.publish(SharePayload(text: "First", files: [file]))
    var received: [String] = []
    let drain = ShareDrain(store: store) { arguments in
      received.append(arguments["text"] as? String ?? "error")
      return received.count > 1
    }
    await drain.resume()?.value
    #expect(received == [])
    drain.ready(.standard)
    await drain.resume()?.value
    #expect(try Data(contentsOf: url) == Data("pdf".utf8))
    await drain.resume()?.value
    #expect(!FileManager.default.fileExists(atPath: url.path))
    try store.beginShare().publish(SharePayload(text: "Second", files: []))
    await drain.resume()?.value
    #expect(received == ["First", "First", "Second"])
    #expect(try store.pending() == [])
  }

  @Test("should report a broken share without skipping it or blocking the next one")
  func unreadablePayload() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let missing = SharePayload.File(path: "/missing", name: "item.pdf", mimeType: "application/pdf")
    try share.publish(SharePayload(text: "Partial", files: [missing]))
    try store.beginShare().publish(SharePayload(text: "Another", files: []))
    var received: [String] = []
    let drain = ShareDrain(store: store) { arguments in
      received.append(arguments["error"] == nil ? arguments["text"] as? String ?? "" : "error")
      return true
    }
    drain.ready(.standard)
    await drain.resume()?.value
    #expect(received.sorted() == ["Another", "error"])
    #expect(try store.pending().isEmpty)
  }

  @Test("should enforce count and cumulative size across files, including exact limits")
  func limits() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let files = try ["a.pdf", "b.pdf"].map { name in
      try Data("PDF".utf8).write(to: share.temporary.appendingPathComponent(name))
      return SharePayload.File(
        path: share.destination.appendingPathComponent(name).path, name: name,
        mimeType: "application/pdf")
    }
    let payload = SharePayload(text: nil, files: files)
    try share.publish(payload)
    #expect(throws: ShareFailure.tooLarge) {
      try SharePayloadStore.read(share.destination, limits: ShareLimits(maxBytes: 5, maxCount: 2))
    }
    #expect(throws: ShareFailure.tooManyFiles(1)) {
      try SharePayloadStore.read(share.destination, limits: ShareLimits(maxBytes: 6, maxCount: 1))
    }
    let exact = try SharePayloadStore.read(
      share.destination, limits: ShareLimits(maxBytes: 6, maxCount: 2))
    #expect(exact == payload)
  }

  @Test("should copy the PDF inside the provider callback even when a file URL is listed first")
  func fileRepresentation() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let share = try store.beginShare()
    let source = directory.appendingPathComponent("document.pdf")
    try Data("%PDF-1.4".utf8).write(to: source)
    let provider = NSItemProvider(object: source as NSURL)
    provider.registerFileRepresentation(
      forTypeIdentifier: UTType.pdf.identifier, fileOptions: [], visibility: .all
    ) { completion in
      completion(source, false, nil)
      return nil
    }
    provider.suggestedName = "report.pdf"
    let item = NSExtensionItem()
    item.attachments = [provider]
    let payload = try await SharePayloadBuilder(staging: share).build(from: [item])
    try share.publish(payload)
    try FileManager.default.removeItem(at: source)
    let result = try SharePayloadStore.read(share.destination, limits: .standard)
    let file = try #require(result.files.first)
    #expect(result.text == nil)
    #expect(file.name == "report.pdf")
    #expect(file.mimeType == "application/pdf")
    #expect(try Data(contentsOf: URL(fileURLWithPath: file.path)) == Data("%PDF-1.4".utf8))
  }

  @Test("should read text however the other app provides it")
  func textRepresentations() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let archived = try NSKeyedArchiver.archivedData(
      withRootObject: "Grüße 👋" as NSString, requiringSecureCoding: true)
    let providers = [
      NSItemProvider(object: "Grüße 👋" as NSString),
      provider(Data("Grüße 👋".utf8), .plainText),
      provider(try #require("Grüße 👋".data(using: .utf16)), .utf16PlainText),
      provider(archived, .plainText),
    ]
    var texts: [String?] = []
    for provider in providers { texts.append(try await build(provider).text) }
    #expect(texts == Array(repeating: "Grüße 👋", count: 4))
  }

  @Test("should share the link of a page instead of its title")
  func linkWithTitle() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let page = NSItemProvider(object: "Example page" as NSString)
    page.registerObject(
      try #require(NSURL(string: "https://example.com/a?b=1")), visibility: .all)
    #expect(
      try await build(page) == SharePayload(text: "https://example.com/a?b=1", files: []))
  }

  @Test("should refuse empty text", arguments: ["", " \n"])
  func emptyText(text: String) async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    await #expect(throws: ShareFailure.unreadable) {
      try await build(NSItemProvider(object: text as NSString))
    }
  }

  @Test("should copy a file that only comes as a link to it")
  func fileLink() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let source = directory.appendingPathComponent("report.pdf")
    try Data("%PDF-1.4".utf8).write(to: source)
    let payload = try await build(NSItemProvider(object: source as NSURL))
    #expect(payload == SharePayload(text: nil, files: [file("0.pdf", "report.pdf", .pdf)]))
  }

  @Test("should store an unnamed photo in its own format, or as PNG if it has none")
  func photoRepresentations() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let photo = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
      context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    }
    let jpeg = try #require(photo.jpegData(compressionQuality: 1))
    let archived = try NSKeyedArchiver.archivedData(
      withRootObject: photo, requiringSecureCoding: true)
    let providers = [provider(jpeg, .image), provider(archived, .image), provider(archived, .png)]
    var files: [SharePayload.File] = []
    for provider in providers { files += try await build(provider).files }
    #expect(
      files == [
        file("0.jpeg", "Photo.jpeg", .jpeg), file("0.png", "Photo.png", .png),
        file("0.png", "Photo.png", .png),
      ])
  }

  @Test("should refuse a photo without a picture in it")
  func brokenPhoto() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    await #expect(throws: ShareFailure.unsupported) {
      try await build(provider(Data("not a photo".utf8), .image))
    }
  }

  private func build(_ provider: NSItemProvider) async throws -> SharePayload {
    let item = NSExtensionItem()
    item.attachments = [provider]
    return try await SharePayloadBuilder(staging: store.beginShare()).build(from: [item])
  }

  private func provider(_ data: Data, _ type: UTType) -> NSItemProvider {
    let provider = NSItemProvider()
    provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) {
      $0(data, nil)
      return nil
    }
    return provider
  }

  private func file(_ path: String, _ name: String, _ type: UTType) -> SharePayload.File {
    SharePayload.File(path: path, name: name, mimeType: type.preferredMIMEType ?? "")
  }

  @Test("should keep the final path component while removing unsafe filename characters")
  func safeFilename() {
    let actual = SharePayloadStore.safeFilename("folder\\photo\u{0000}.jpg", fallback: "image.jpg")
    #expect(actual == "photo.jpg")
  }

  @Test("should use the fallback for empty and reserved filenames", arguments: [".", "..", ""])
  func fallbackFilename(name: String) {
    #expect(SharePayloadStore.safeFilename(name, fallback: "document.pdf") == "document.pdf")
  }
}
