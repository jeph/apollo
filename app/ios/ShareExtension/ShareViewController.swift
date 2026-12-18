import Foundation
import ImageIO
import SwiftUI
import UIKit

@MainActor
final class ShareViewController: UIViewController {
  private let store = SharePayloadStore.appGroup
  private let model = ShareComposerModel()
  private var preparation: Task<Void, Never>?
  private var staging: SharePayloadStore.Staging?

  override func viewDidLoad() {
    super.viewDidLoad()
    preferredContentSize = CGSize(width: 0, height: 410)
    let composer = ShareComposer(
      model: model,
      cancel: { [weak self] in self?.cancel() },
      save: { [weak self] in self?.save() })
    let host = UIHostingController(rootView: composer)
    addChild(host)
    host.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(host.view)
    NSLayoutConstraint.activate([
      host.view.topAnchor.constraint(equalTo: view.topAnchor),
      host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
    ])
    host.didMove(toParent: self)
    preparation = Task { [weak self] in await self?.prepare() }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed { discard() }
  }

  private func prepare() async {
    do {
      let (destinations, share) = try await Task.detached { [store] in
        try (store.destinations(), store.beginShare())
      }.value
      staging = share
      try Task.checkCancellation()
      model.destinations = destinations
      let payload = try await SharePayloadBuilder(staging: share).build(
        from: extensionContext?.inputItems ?? [])
      try Task.checkCancellation()
      model.payload = payload
      if let file = payload.files.first, file.mimeType.hasPrefix("image/") {
        let url = share.temporary.appendingPathComponent(
          URL(fileURLWithPath: file.path).lastPathComponent)
        model.thumbnail = await Task.detached { thumbnail(at: url) }.value
      }
    } catch {
      discard()
      model.error = (error as? ShareFailure ?? .unreadable).localizedDescription
    }
  }

  private func save() {
    guard let staging, var payload = model.payload, !model.saving else { return }
    let question = model.question.trimmingCharacters(in: .whitespacesAndNewlines)
    payload.question = question.isEmpty ? nil : question
    payload.conversationId = model.selected?.id
    model.saving = true
    Task {
      do {
        try await Task.detached { [store, payload] in
          if let id = payload.conversationId {
            guard try store.destinations().contains(where: { $0.id == id }) else {
              throw ShareFailure.destinationUnavailable
            }
          }
          try staging.publish(payload)
        }.value
        self.staging = nil
        extensionContext?.completeRequest(returningItems: nil)
      } catch ShareFailure.destinationUnavailable {
        model.destinations = []
        model.selected = nil
        model.error = ShareFailure.destinationUnavailable.localizedDescription
        model.saving = false
      } catch {
        discard()
        model.payload = nil
        model.error = "Apollo couldn’t save this share. Try sharing it again."
        model.saving = false
      }
    }
  }

  private func discard() {
    preparation?.cancel()
    staging?.discard()
    staging = nil
  }

  private func cancel() {
    discard()
    extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
  }
}

private func thumbnail(at url: URL) -> CGImage? {
  guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
  let options: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: 160,
    kCGImageSourceShouldCacheImmediately: true,
  ]
  return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

@MainActor
private final class ShareComposerModel: ObservableObject {
  @Published var destinations: [ShareDestination] = []
  @Published var selected: ShareDestination?
  @Published var payload: SharePayload?
  @Published var thumbnail: CGImage?
  @Published var question = ""
  @Published var error: String?
  @Published var saving = false
}

private struct ShareComposer: View {
  @ObservedObject var model: ShareComposerModel
  let cancel: () -> Void
  let save: () -> Void
  @State private var choosing = false
  @Environment(\.colorScheme) private var scheme

  private var accent: Color {
    scheme == .dark
      ? Color(red: 0.796, green: 0.651, blue: 0.969)
      : Color(red: 0.533, green: 0.224, blue: 0.937)
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button("Cancel", action: cancel)
        Spacer()
        Text("Send to Apollo").font(.headline)
        Spacer()
        Color.clear.frame(width: 50, height: 1)
      }
      .padding()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          destination
          if let payload = model.payload {
            preview(payload)
            TextField("Add a question (optional)", text: $model.question)
              .padding(14)
              .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.35)))
          } else if model.error == nil {
            ProgressView("Preparing share…").frame(maxWidth: .infinity)
          }
          if let error = model.error { Text(error).foregroundColor(.red).font(.callout) }
          Button(action: save) {
            Text("Save to Apollo").bold().foregroundColor(scheme == .dark ? .black : .white)
              .frame(maxWidth: .infinity).padding(.vertical, 7)
          }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
          .disabled(model.payload == nil)
          Text("Open Apollo to review and send your draft.")
            .font(.footnote).foregroundColor(.secondary).frame(maxWidth: .infinity)
        }
        .padding(.horizontal).padding(.bottom)
      }
    }
    .disabled(model.saving)
    .sheet(isPresented: $choosing) { DestinationPicker(model: model).tint(accent) }
    .tint(accent)
  }

  private var destination: some View {
    Button {
      choosing = true
    } label: {
      HStack(spacing: 6) {
        Text("To").foregroundColor(.secondary)
        Image(systemName: model.selected == nil ? "square.and.pencil" : "bubble.left")
        Text(model.selected?.title ?? "New chat").fontWeight(.semibold).lineLimit(1)
        if model.selected?.draft == true { Text("Draft").foregroundColor(.orange) }
        Image(systemName: "chevron.down").font(.caption)
      }
      .font(.subheadline).padding(.horizontal, 12).padding(.vertical, 8)
      .background(accent.opacity(0.12), in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
  }

  private func preview(_ payload: SharePayload) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      if let file = payload.files.first {
        HStack {
          if let thumbnail = model.thumbnail {
            Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
              .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 10))
          } else {
            badge(file.mimeType.hasPrefix("image/") ? "photo" : "doc.richtext")
          }
          Text(file.name).lineLimit(1).truncationMode(.middle)
          if payload.files.count > 1 { Text("+\(payload.files.count - 1)").fontWeight(.semibold) }
        }
      }
      if let text = payload.text {
        let excerpt = String(text.prefix(240))
        let link = excerpt.hasPrefix("https://") || excerpt.hasPrefix("http://")
        HStack(spacing: 12) {
          badge(link ? "link" : "text.quote")
          VStack(alignment: .leading, spacing: 3) {
            Text(link ? "Shared link" : "Selected text").fontWeight(.semibold)
            Text(verbatim: excerpt).lineLimit(3).foregroundColor(.secondary)
          }
        }
      }
    }
    .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(12)
    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
  }

  private func badge(_ symbol: String) -> some View {
    Image(systemName: symbol).font(.title3).foregroundColor(accent)
      .frame(width: 40, height: 40).background(
        accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
  }
}

private struct DestinationPicker: View {
  @ObservedObject var model: ShareComposerModel
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""

  private var matches: [ShareDestination] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if term.isEmpty { return model.destinations }
    return model.destinations.filter {
      $0.title.localizedStandardContains(term) || $0.preview.localizedStandardContains(term)
    }
  }

  var body: some View {
    NavigationView {
      List {
        row(nil)
        Section("Recent conversations") {
          let results = matches
          if results.isEmpty {
            Text(query.isEmpty ? "No recent conversations" : "No matches").foregroundColor(
              .secondary)
          }
          ForEach(results) { row($0) }
        }
      }
      .searchable(
        text: $query, placement: .navigationBarDrawer(displayMode: .always),
        prompt: "Search conversations"
      )
      .navigationTitle("Send to").navigationBarTitleDisplayMode(.inline)
      .toolbar { Button("Cancel") { dismiss() } }
    }
    .navigationViewStyle(.stack)
  }

  private func row(_ chat: ShareDestination?) -> some View {
    Button {
      model.selected = chat
      model.error = model.payload == nil ? model.error : nil
      dismiss()
    } label: {
      HStack {
        Image(systemName: chat == nil ? "square.and.pencil" : "bubble.left")
        VStack(alignment: .leading) {
          Text(chat?.title ?? "New chat").lineLimit(1).foregroundColor(.primary)
          if let chat {
            HStack {
              if chat.draft { Text("Draft").foregroundColor(.orange) }
              if chat.preview != chat.title {
                Text(chat.preview).foregroundColor(.secondary).lineLimit(1)
              }
            }.font(.caption)
          }
        }
        Spacer()
        if model.selected?.id == chat?.id { Image(systemName: "checkmark") }
      }
    }
  }
}
