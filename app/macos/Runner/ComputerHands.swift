import ApplicationServices
import FlutterMacOS

@MainActor
final class ComputerHands: NSObject {
  private let channel: FlutterMethodChannel
  private let input: OwnInput
  private let mouse: Mouse
  private let keyboard: Keyboard
  private var commands: [UUID: Task<Void, Never>] = [:]

  init(messenger: FlutterBinaryMessenger, input: OwnInput, limits: PilotLimits) {
    channel = FlutterMethodChannel(name: "apollo/computer-hands", binaryMessenger: messenger)
    self.input = input
    mouse = Mouse(input: input, limits: limits)
    keyboard = Keyboard(input: input, limits: limits)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      let arguments = Arguments(call.arguments)
      switch call.method {
      // `CGPreflightPostEventAccess` keeps its first answer until Apollo restarts.
      case "areAllowed": result(AXIsProcessTrusted())
      case "askForPermission":
        CGRequestPostEventAccess()
        result(nil)
      case "releaseAll":
        releaseAll()
        result(nil)
      default:
        let id = UUID()
        commands[id] = Task {
          defer {
            self.commands[id] = nil
            self.prepareForCrash()
          }
          do throws(HandsProblem) {
            try await self.carryOut(call.method, arguments)
            result(nil)
          } catch {
            result(FlutterError(code: error.rawValue, message: nil, details: nil))
          }
        }
      }
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(releaseBeforeEnd),
      name: NSApplication.willTerminateNotification,
      object: nil
    )
  }

  private func releaseAll() {
    for command in commands.values { command.cancel() }
    mouse.releaseAll()
    keyboard.releaseAll()
    prepareForCrash()
  }

  @objc private func releaseBeforeEnd() {
    let isHolding = !releases.isEmpty
    releaseAll()
    if isHolding { Thread.sleep(forTimeInterval: CrashRelease.pauseBeforeEnd) }
  }

  private var releases: [CGEvent] { mouse.releases + keyboard.releases }

  private func prepareForCrash() { CrashRelease.prepare(releases) }

  private func carryOut(_ command: String, _ arguments: Arguments) async throws(HandsProblem) {
    guard !Task.isCancelled else { throw .failed }
    guard AXIsProcessTrusted() else { throw .notAllowed }
    switch command {
    case "moveTo", "pressButton", "releaseButton", "scroll":
      try await useMouse(command, arguments)
    default: try await useKeyboard(command, arguments)
    }
  }

  private func useMouse(
    _ command: String, _ arguments: Arguments
  ) async throws(HandsProblem) {
    let flags = keyboard.flags
    switch command {
    case "moveTo":
      guard let place = arguments.place else { throw .failed }
      try mouse.move(to: place, flags: flags)
    case "pressButton":
      try await mouse.press(arguments.button(), clickCount: arguments.clickCount, flags: flags)
    case "releaseButton":
      try mouse.release(arguments.button(), clickCount: arguments.clickCount, flags: flags)
    default:
      try mouse.scroll(
        right: arguments.number("right"), down: arguments.number("down"), flags: flags)
    }
  }

  private func useKeyboard(
    _ command: String, _ arguments: Arguments
  ) async throws(HandsProblem) {
    if command != "releaseKey" { try await input.waitForFocus() }
    switch command {
    case "pressKey": try keyboard.press(arguments.key())
    case "releaseKey": try keyboard.release(arguments.key())
    case "useShortcut": try keyboard.use(arguments.shortcut())
    case "type": try await keyboard.type(arguments.text("text"))
    default: throw .unsupported
    }
  }
}

private struct Arguments {
  private let values: [String: Any]
  let place: DisplayPlace?

  init(_ value: Any?) {
    values = value as? [String: Any] ?? [:]
    place = DisplayPlace(value)
  }

  var clickCount: Int { values["clickCount"] as? Int ?? 1 }

  func text(_ name: String) throws(HandsProblem) -> String {
    guard let text = values[name] as? String else { throw .failed }
    return text
  }

  func number(_ name: String) throws(HandsProblem) -> Double {
    guard let number = values[name] as? Double else { throw .failed }
    return number
  }

  func button() throws(HandsProblem) -> Mouse.Button {
    guard let button = Mouse.Button(rawValue: try text("button")) else { throw .unsupported }
    return button
  }

  func shortcut() throws(HandsProblem) -> SystemShortcut {
    guard let shortcut = SystemShortcut(rawValue: try text("shortcut")) else { throw .unsupported }
    return shortcut
  }

  func key() throws(HandsProblem) -> Keyboard.Key {
    if let name = values["special"] as? String { return .special(name) }
    return .character(try text("character"))
  }
}
