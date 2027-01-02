import Foundation

struct InstalledApp: Equatable {
  /// The first is the one the user sees.
  let names: [String]
  let path: String
  let isApollo: Bool

  /// `FileManager.displayName(atPath:)` only knows the languages that Apollo itself speaks.
  init?(at url: URL, languages: [String]) {
    guard let bundle = Bundle(url: url) else { return nil }
    let file = url.deletingPathExtension().lastPathComponent
    let original = Bundle.nameKeys.compactMap { bundle.infoDictionary?[$0] as? String }
    // Somebody has changed the name of the file, which the Finder shows then.
    let isRenamed = !original.contains { $0.onlyLetters == file.onlyLetters }
    let given = [bundle.name(in: languages), bundle.name(in: ["en"]), original.first]
    var names: [String] = []
    for case let name? in (isRenamed ? [] : given) + [file] where !names.contains(name) {
      names.append(name)
    }
    self.names = names
    path = url.path
    isApollo = bundle.isApollo
  }

  @concurrent
  static func all(in folders: [URL], languages: [String]) async -> [Self] {
    let urls = folders.flatMap { folder in
      if folder.isApp { return [folder] }
      let files = FileManager.default.enumerator(
        at: folder, includingPropertiesForKeys: nil,
        options: [.skipsPackageDescendants, .skipsHiddenFiles])
      return (files?.allObjects as? [URL] ?? []).filter(\.isApp)
    }
    // A link to an app isn't a second app.
    var seen: Set<URL> = []
    return urls.map { $0.resolvingSymlinksInPath() }
      .filter { seen.insert($0).inserted }
      .compactMap { Self(at: $0, languages: languages) }
  }
}

extension Bundle {
  fileprivate static let nameKeys = ["CFBundleDisplayName", "CFBundleName"]

  var isApollo: Bool { Self.isApollo(bundleIdentifier) }

  /// Also another Apollo, such as the one for development.
  static func isApollo(_ identifier: String?) -> Bool {
    identifier == "io.jeph.apollo" || identifier?.hasPrefix("io.jeph.apollo.") == true
  }

  fileprivate func name(in languages: [String]) -> String? {
    let localizations = Self.preferredLocalizations(
      from: localizations, forPreferences: languages
    ).map(Locale.Language.init(identifier:))
    return Self.nameKeys.lazy
      .map { key in
        let name = self.localizedString(
          forKey: key, value: nil, table: "InfoPlist", localizations: localizations)
        return name == key ? nil : name
      }
      .compactMap(\.self).first
  }
}

extension String {
  fileprivate var onlyLetters: String { lowercased().filter { $0.isLetter || $0.isNumber } }
}

extension URL {
  fileprivate var isApp: Bool { pathExtension == "app" }
}
