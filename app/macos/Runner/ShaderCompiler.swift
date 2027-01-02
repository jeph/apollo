import Cocoa
import FlutterMacOS

/// Runs a second Flutter engine without a window, which draws new shaders once. It stays for the
/// next ones, because starting an engine holds up the app's own windows for a moment.
@MainActor
final class ShaderCompiler {
  private let channel: FlutterMethodChannel
  private var helper: FlutterEngine?
  private var helperView: FlutterViewController?
  private var helperChannel: FlutterMethodChannel?
  private var waiting: [(arguments: Any?, result: FlutterResult)] = []
  private var isReady = false
  private var isLate = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/shaders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "compile" else { return ApolloMethodNotImplemented(result) }
      self?.compile(call.arguments, result: result)
    }
  }

  private func compile(_ request: Any?, result: @escaping FlutterResult) {
    guard helper != nil || startHelper() else { return result(nil) }
    if isReady {
      helperChannel?.invokeMethod("compile", arguments: request, result: result)
      return
    }
    guard !isLate else { return result(nil) }
    waiting.append((request, result))
  }

  /// Without the helper, the app's own engine compiles the shaders when it loads them.
  private func stopWaiting() {
    guard !isReady else { return }
    isLate = true
    let requests = waiting
    waiting = []
    for request in requests { request.result(nil) }
  }

  private func startHelper() -> Bool {
    let engine = keepingQuitHandler {
      FlutterEngine(name: "apollo.shaders", project: nil, allowHeadlessExecution: true)
    }
    // A view gives the engine the colors of Apollo's windows, without ever being in one.
    let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    controller.view.frame.size = NSSize(width: 1, height: 1)
    guard engine.run(withEntrypoint: "compileShaders") else { return false }
    let messenger = engine.binaryMessenger
    let channel = FlutterMethodChannel(name: "apollo/shaders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] _, result in
      result(nil)
      self?.helperIsReady()
    }
    helper = engine
    helperView = controller
    helperChannel = channel
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.stopWaiting() }
    return true
  }

  /// Each new engine makes itself the one that macOS asks before quitting.
  private func keepingQuitHandler(_ makeEngine: () -> FlutterEngine) -> FlutterEngine {
    let key = "terminationHandler"
    guard let delegate = NSApp.delegate as? FlutterAppDelegate,
      delegate.responds(to: NSSelectorFromString(key)),
      delegate.responds(to: NSSelectorFromString("setTerminationHandler:"))
    else { return makeEngine() }
    let handler = delegate.value(forKey: key)
    let engine = makeEngine()
    delegate.setValue(handler, forKey: key)
    return engine
  }

  private func helperIsReady() {
    isReady = true
    let requests = waiting
    waiting = []
    for request in requests { compile(request.arguments, result: request.result) }
  }
}
