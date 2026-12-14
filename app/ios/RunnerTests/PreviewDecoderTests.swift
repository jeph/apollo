import CryptoKit
import Foundation
import Testing

struct PreviewVector: Decodable {
  private final class BundleMarker {}

  let key: Data
  let conversationID: String
  let kind: String
  let title: String
  let body: String
  let preview: String

  private enum CodingKeys: String, CodingKey {
    case key = "key_hex"
    case conversationID = "conversation_id"
    case kind, title, body, preview
  }

  static func load() throws -> PreviewVector {
    let bundle = Bundle(for: BundleMarker.self)
    let url = try #require(bundle.url(forResource: "push_preview", withExtension: "json"))
    let json = JSONDecoder()
    json.dataDecodingStrategy = .custom { decoder in
      let hex = try decoder.singleValueContainer().decode(String.self)
      return try Data(
        stride(from: 0, to: hex.count, by: 2).map { offset in
          let pair = hex.dropFirst(offset).prefix(2)
          return try #require(UInt8(pair, radix: 16))
        })
    }
    return try json.decode(PreviewVector.self, from: Data(contentsOf: url))
  }
}

struct PreviewDecoderTests {
  private let vector: PreviewVector
  private let decoder = PreviewDecoder()

  init() throws {
    vector = try PreviewVector.load()
  }

  @Test("should decrypt the plugin's Unicode preview")
  func shouldDecryptPluginPreview() {
    let expected = Preview(title: vector.title, body: vector.body)
    #expect(decode(vector.preview) == expected)
  }

  @Test("should reject changes to the nonce, ciphertext or tag", arguments: [0, 16, -4])
  func shouldRejectTampering(offset: Int) {
    var envelope = vector.preview
    let start = offset < 0 ? envelope.endIndex : envelope.startIndex
    let index = envelope.index(start, offsetBy: offset)
    envelope.replaceSubrange(index...index, with: envelope[index] == "A" ? "B" : "A")
    #expect(decode(envelope) == nil)
  }

  @Test("should reject incorrect keys and invalid key lengths", arguments: [31, 32, 33])
  func shouldRejectBadKey(length: Int) {
    let preview = decoder.decode(
      vector.preview,
      key: Data(repeating: 0, count: length),
      conversationID: vector.conversationID,
      kind: vector.kind
    )
    #expect(preview == nil)
  }

  @Test("should reject a preview for a different conversation or kind")
  func shouldAuthenticateMetadata() {
    let conversation = decoder.decode(
      vector.preview,
      key: vector.key,
      conversationID: "other",
      kind: vector.kind
    )
    let kind = decoder.decode(
      vector.preview,
      key: vector.key,
      conversationID: vector.conversationID,
      kind: "other"
    )
    #expect(conversation == nil)
    #expect(kind == nil)
  }

  @Test("should reject malformed or truncated envelopes", arguments: ["", "A", "AAAA", "!@#$"])
  func shouldRejectMalformedEnvelope(envelope: String) {
    #expect(decode(envelope) == nil)
  }

  @Test("should reject standard base64 and padded base64url")
  func shouldRequireUnpaddedBase64URL() throws {
    let standard = vector.preview.replacingOccurrences(of: "_", with: "/")
    let envelope = try seal(Data(#"{"title":"a","body":"b"}"#.utf8))
    #expect(decode(standard) == nil)
    #expect(decode(envelope) == Preview(title: "a", body: "b"))
    #expect(decode(envelope + "==") == nil)
  }

  @Test(
    "should reject authenticated plaintext without UTF-8 JSON title and body strings",
    arguments: [
      Data([0xFF]),
      Data("invalid".utf8),
      Data(#"{"title":"a"}"#.utf8),
      Data(#"{"title":5,"body":"b"}"#.utf8),
      Data(#"{"title":"a","body":"b"}"#.utf8.flatMap { [$0, 0] }),
    ]
  )
  func shouldRejectMalformedPlaintext(plaintext: Data) throws {
    let envelope = try seal(plaintext)
    #expect(decode(envelope) == nil)
  }

  @Test("should accept an envelope exactly 2250 bytes long")
  func shouldAcceptLimit() throws {
    let body = String(repeating: "x", count: 2_199)
    let envelope = try seal(Data(#"{"title":"a","body":"\#(body)"}"#.utf8))
    #expect(decode(envelope) == Preview(title: "a", body: body))
  }

  @Test("should reject a valid envelope one byte over the limit")
  func shouldRejectOversize() throws {
    let body = String(repeating: "x", count: 2_200)
    let envelope = try seal(Data(#"{"title":"a","body":"\#(body)"}"#.utf8))
    #expect(decode(envelope) == nil)
  }

  private func decode(_ envelope: String) -> Preview? {
    decoder.decode(
      envelope,
      key: vector.key,
      conversationID: vector.conversationID,
      kind: vector.kind
    )
  }

  private func seal(_ plaintext: Data) throws -> String {
    let aad = Data("apollo.push.v1:\(vector.conversationID):\(vector.kind)".utf8)
    let key = SymmetricKey(data: vector.key)
    let box = try ChaChaPoly.seal(plaintext, using: key, authenticating: aad)
    return box.combined.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}
