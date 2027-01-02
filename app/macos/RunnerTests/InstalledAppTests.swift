import Foundation
import Testing

final class InstalledAppTests {
  private let folder = FileManager.default.temporaryDirectory.appending(
    path: UUID().uuidString, directoryHint: .isDirectory)

  deinit { try? FileManager.default.removeItem(at: folder) }

  @Test("should name an app first in the user's language, then in English")
  func userLanguage() throws {
    let url = try makeApp("Calculator", localized: ["de": "Rechner", "en": "Calculator"])

    let app = try #require(InstalledApp(at: url, languages: ["ja", "de-AT", "en"]))

    #expect(app.names == ["Rechner", "Calculator"])
  }

  @Test("should use the English name if the app doesn't speak the user's language")
  func otherLanguage() throws {
    let url = try makeApp("FindMy", localized: ["en": "Find My"])

    let app = try #require(InstalledApp(at: url, languages: ["de"]))

    #expect(app.names == ["Find My", "FindMy"])
  }

  @Test("should tell apart two versions of an app by the names of their files")
  func renamed() throws {
    let url = try makeApp("Editor", file: "Editor-beta", localized: ["en": "Editor"])

    let app = try #require(InstalledApp(at: url, languages: ["en"]))

    #expect(app.names == ["Editor-beta"])
  }

  @Test(
    "should recognize every version of Apollo",
    arguments: [
      ("io.jeph.apollo", true), ("io.jeph.apollo.dev", true), ("io.jeph.apollonia", false),
    ])
  func apollo(identifier: String, isApollo: Bool) throws {
    let url = try makeApp("Apollo", identifier: identifier)

    #expect(InstalledApp(at: url, languages: ["en"])?.isApollo == isApollo)
  }

  @Test("should find apps in folders, but not the helpers inside other apps")
  func nestedFolders() async throws {
    _ = try makeApp("Notes")
    _ = try makeApp("Disk Utility", file: "Utilities/Disk Utility")
    _ = try makeApp("Helper", file: "Notes.app/Contents/Helper")

    let apps = await InstalledApp.all(in: [folder], languages: ["en"])

    #expect(Set(apps.flatMap(\.names)) == ["Notes", "Disk Utility"])
  }

  @Test("should list an app once if there is a link to it")
  func linkedApp() async throws {
    let url = try makeApp("Notes")
    try FileManager.default.createSymbolicLink(
      at: folder.appending(path: "Link.app"), withDestinationURL: url)

    let apps = await InstalledApp.all(in: [folder], languages: ["en"])

    #expect(apps.map(\.names) == [["Notes"]])
  }

  private func makeApp(
    _ name: String, file: String? = nil, identifier: String = "com.example.app",
    localized: [String: String] = [:]
  ) throws -> URL {
    let url = folder.appending(path: "\(file ?? name).app")
    let resources = url.appending(path: "Contents/Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    try write(
      ["CFBundleIdentifier": identifier, "CFBundleDisplayName": name],
      to: url.appending(path: "Contents/Info.plist"))
    for (language, name) in localized {
      let strings = resources.appending(path: "\(language).lproj")
      try FileManager.default.createDirectory(at: strings, withIntermediateDirectories: true)
      try write(["CFBundleDisplayName": name], to: strings.appending(path: "InfoPlist.strings"))
    }
    return url
  }

  private func write(_ values: [String: String], to file: URL) throws {
    try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
      .write(to: file)
  }
}
