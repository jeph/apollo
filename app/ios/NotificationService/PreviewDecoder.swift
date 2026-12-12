import CryptoKit
import Foundation

struct Preview: Decodable, Equatable {
  let title: String
  let body: String
}

struct PreviewDecoder {
  private static let maximumEnvelopeBytes = 2_250

  func decode(_ envelope: String, key: Data, conversationID: String, kind: String) -> Preview? {
    guard key.count == 32,
          let combined = decodeEnvelope(envelope),
          let box = try? ChaChaPoly.SealedBox(combined: combined) else {
      return nil
    }

    let aad = Data("apollo.push.v1:\(conversationID):\(kind)".utf8)
    let symmetricKey = SymmetricKey(data: key)
    guard let plaintext = try? ChaChaPoly.open(box, using: symmetricKey, authenticating: aad),
          !plaintext.contains(0) else {
      return nil
    }
    return try? JSONDecoder().decode(Preview.self, from: plaintext)
  }

  private func decodeEnvelope(_ envelope: String) -> Data? {
    let count = envelope.utf8.count
    guard count <= Self.maximumEnvelopeBytes * 4 / 3,
          count % 4 != 1,
          !envelope.contains(where: { $0 == "+" || $0 == "/" || $0 == "=" }) else {
      return nil
    }

    var base64 = envelope.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    let padding = (4 - count % 4) % 4
    base64 += String(repeating: "=", count: padding)
    guard let data = Data(base64Encoded: base64),
          padding == 0 || data.base64EncodedString() == base64 else {
      return nil
    }
    return data
  }
}
