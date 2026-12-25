import AVFoundation
import Foundation
import Testing
import UIKit

@testable import Runner

struct RunnerTests {
  @Test("should exclude the database and preferences directories from backups on launch")
  func excludePersistentData() throws {
    let files = FileManager.default
    let documents = try files.url(
      for: .documentDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )
    let library = try files.url(
      for: .libraryDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )

    let documentValues = try documents.resourceValues(forKeys: [.isExcludedFromBackupKey])
    let libraryValues = try library.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(documentValues.isExcludedFromBackup == true)
    #expect(libraryValues.isExcludedFromBackup == true)
  }
}

struct AttachmentFileTests {
  @Test("should preserve previous downloads and copy the original bytes under a numbered name")
  func duplicateDownloads() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: folder) }
    let source = folder.appendingPathComponent("cache")
    let original = folder.appendingPathComponent("résumé.v2.pdf")
    let previous = folder.appendingPathComponent("résumé.v2 (1).pdf")
    let expected = folder.appendingPathComponent("résumé.v2 (2).pdf")
    let bytes = Data([0, 255, 128])
    try bytes.write(to: source)
    try Data([1]).write(to: original)
    try Data([2]).write(to: previous)
    let file = try #require(
      AttachmentFile(arguments: [
        "path": source.path, "name": original.lastPathComponent, "mimeType": "application/pdf",
      ])
    )

    try file.copy(to: folder, using: files)

    #expect(try Data(contentsOf: original) == Data([1]))
    #expect(try Data(contentsOf: previous) == Data([2]))
    #expect(try Data(contentsOf: expected) == bytes)
    #expect(try Data(contentsOf: source) == bytes)
  }
}

struct ReadNotificationTests {
  @Test("should dismiss only numbered replies through each conversation's local read position")
  func localReads() throws {
    let arguments: NSDictionary = [
      "pairing": "phone",
      "reads": ["first": 9, "second": 4_294_967_297],
    ]
    let delivered = [
      reply("8"),
      reply("9"),
      reply("10"),
      reply("9", pairing: "other"),
      reply("9", kind: "waiting"),
      reply("4294967297", conversation: "second"),
      reply("4294967298", conversation: "second"),
      reply("1", conversation: "third"),
      reply(nil),
      reply("invalid"),
      reply("0"),
    ]

    let local = Runner.ReplyDismissal(arguments: arguments)
    let dismissal = try #require(local)

    let dismissed = delivered.filter { dismissal.matches($0) }
    #expect(dismissed == [reply("8"), reply("9"), reply("4294967297", conversation: "second")])
  }

  @Test("should dismiss numbered Inbox cards and replies at independent local read positions")
  func localInboxRead() throws {
    let arguments: NSDictionary = ["pairing": "phone", "reads": ["inbox": 12, "first": 9]]
    let delivered = [
      inbox("11"), inbox("12"), inbox("13"), inbox(nil), inbox("0"), inbox("invalid"),
      inbox("12", pairing: "other"), reply("12", conversation: "inbox"),
      reply("9", kind: "inbox"), reply("9"), reply("10"),
    ]

    let local = Runner.ReplyDismissal(arguments: arguments)
    let dismissal = try #require(local)
    let dismissed = delivered.filter { dismissal.matches($0) }

    #expect(dismissed == [inbox("11"), inbox("12"), reply("9")])
  }

  @MainActor
  @Test("should remove only matching Inbox cards through a silent read's card ID")
  func silentInboxRead() {
    var remaining = [inbox("19"), inbox("20"), inbox("21"), inbox(nil), reply("19")]
    let handler = ReadNotificationHandler { dismissal, completion in
      remaining.removeAll { dismissal.matches($0) }
      completion(true)
    }
    let read = reply("20", conversation: "inbox", kind: "read")

    let handled = handler.application(.shared, didReceiveRemoteNotification: read) { _ in }

    #expect(handled)
    #expect(remaining == [inbox("21"), inbox(nil), reply("19")])
  }

  @MainActor
  @Test("should complete a silent read once after removing only replies through its message ID")
  func silentRead() throws {
    let delivered = [reply("19"), reply("20"), reply("21"), reply("19", kind: "waiting")]
    var remaining = delivered
    var finish: ReplyDismissal.Completion?
    let handler = ReadNotificationHandler { dismissal, completion in
      remaining.removeAll { dismissal.matches($0) }
      finish = completion
    }
    var results: [UIBackgroundFetchResult] = []
    let read = reply("20", kind: "read")

    let handled = handler.application(.shared, didReceiveRemoteNotification: read) {
      results.append($0)
    }

    #expect(handled)
    #expect(results.isEmpty)
    #expect(remaining == [reply("21"), reply("19", kind: "waiting")])
    let complete = try #require(finish)
    complete(true)
    #expect(results == [.newData])
  }

  @MainActor
  @Test("should leave challenges, alerts and malformed read pushes to Firebase")
  func leaveOtherPushesToFirebase() {
    let handler = ReadNotificationHandler { _, _ in Issue.record("Unexpected dismissal") }
    let pushes = [
      ["push_request": "request", "binding": "binding", "challenge": "challenge"],
      reply("23"),
      inbox("23"),
      reply("1", kind: "waiting"),
      reply(nil, kind: "read"),
      reply("-2", kind: "read"),
      reply("18446744073709551616", kind: "read"),
      reply("23", pairing: "", kind: "read"),
      reply("23", conversation: "", kind: "read"),
    ]

    for push in pushes {
      let handled = handler.application(.shared, didReceiveRemoteNotification: push) { _ in
        Issue.record("Unexpected completion")
      }
      #expect(!handled)
    }
  }

  private func inbox(_ id: String?, pairing: String = "phone") -> [String: String] {
    reply(id, pairing: pairing, conversation: "inbox", kind: "inbox")
  }

  private func reply(
    _ id: String?,
    pairing: String = "phone",
    conversation: String = "first",
    kind: String = "reply"
  ) -> [String: String] {
    var info = ["pairing": pairing, "conversation_id": conversation, "kind": kind]
    info["message_id"] = id
    return info
  }
}

struct VoiceWaveformTests {
  @Test("should measure each part of the recording by itself")
  func measureParts() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: file) }
    try write([0, 0, 0.5, -0.5, 1, 1, 0, 0], to: file)

    let waveform = try #require(VoiceWaveform(arguments: ["path": file.path, "bars": 4]))

    #expect(try waveform.levels() == [0, 0.5, 1, 0])
  }

  @Test("should have no levels for a recording with fewer samples than bars")
  func shortRecording() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: file) }
    try write([1, 1], to: file)

    let waveform = try #require(VoiceWaveform(arguments: ["path": file.path, "bars": 4]))

    #expect(try waveform.levels().isEmpty)
  }

  private func write(_ samples: [Float], to file: URL) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
    let count = AVAudioFrameCount(samples.count)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
    buffer.frameLength = count
    let channel = try #require(buffer.floatChannelData?[0])
    channel.update(from: samples, count: samples.count)
    try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
  }
}
