import Cocoa
import FlutterMacOS
import Foundation

class MainFlutterWindow: NSWindow {
  private var updates: MacUpdates?
  private var states: WindowStateReporter?
  private var displays: Displays?
  private var plugins: WindowPlugins?
  private var computerStates: ComputerStates?
  private var computerApps: ComputerApps?
  private var statusIcon: StatusIcon?
  private var shortcut: GlobalShortcut?
  private var loginItem: LoginItem?
  private var screenShare: ScreenShare?
  private var screenReader: ScreenReader?
  private var screenshots: Screenshots?
  private var shaderCompiler: ShaderCompiler?
  private var computerHands: ComputerHands?
  private var userWatch: UserWatch?
  private var freedomReporter: FreedomReporter?
  private var frameBeforeFullScreen: NSRect?

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    super.performKeyEquivalent(with: event.resolvingPasteCommandKey)
  }

  override func makeKeyAndOrderFront(_ sender: Any?) {
    super.makeKeyAndOrderFront(sender)
    states?.windowDidOpenOrClose(self)
  }

  override func close() {
    let isFullScreen = styleMask.contains(.fullScreen)
    super.close()
    if isFullScreen, let frameBeforeFullScreen { setFrame(frameBeforeFullScreen, display: false) }
    states?.windowDidOpenOrClose(self)
  }

  // Left alone, Flutter only starts once its view appears, and misses that the window opened.
  func start() {
    (contentViewController as? FlutterViewController)?.engine.run(withEntrypoint: nil)
    states?.windowDidOpenOrClose(self)
    if loginItem?.startsWithoutWindow != true { makeKeyAndOrderFront(nil) }
  }

  @objc private func willEnterFullScreen(_ notification: Notification) {
    frameBeforeFullScreen = frame
  }

  override func awakeFromNib() {
    MainActor.assumeIsolated { configureWindow() }
    super.awakeFromNib()
  }

  private func answerTimeZone(through messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "apollo/time-zone", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "name" else {
        ApolloMethodNotImplemented(result)
        return
      }
      result(TimeZone.autoupdatingCurrent.identifier)
    }
  }

  private func answerPaste(through messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "apollo/clipboard", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "files" else {
        ApolloMethodNotImplemented(result)
        return
      }
      switch CopiedFiles(.general) {
      case .files(let urls): result(urls.map(\.encoded))
      case .picture(let data): result(FlutterStandardTypedData(bytes: data))
      case nil: result(nil)
      }
    }
  }

  private func connectServices(messenger: FlutterBinaryMessenger, views: AppViews) {
    VoiceWaveform.register(with: messenger)
    SoundEngines.keep()
    MicrophoneMute.register(with: messenger)
    CallLoudness.register(with: messenger)
    MicrophoneWatch.register(with: messenger)
    displays = Displays(messenger: messenger)
    let input = OwnInput()
    let limits = PilotLimits()
    computerHands = ComputerHands(messenger: messenger, input: input, limits: limits)
    freedomReporter = FreedomReporter(messenger: messenger, limits: limits)
    userWatch = UserWatch(messenger: messenger, input: input, limits: limits)
    computerStates = ComputerStates(messenger: messenger)
    computerApps = ComputerApps(messenger: messenger)
    screenShare = ScreenShare(
      messenger: messenger, windows: FloatingWindows(messenger: messenger, views: views))
    screenReader = ScreenReader(messenger: messenger)
    screenshots = Screenshots(messenger: messenger, defaults: .standard)
    shaderCompiler = ShaderCompiler(messenger: messenger)
    updates = MacUpdates(messenger: messenger, defaults: .standard, bundle: .main)
    answerPaste(through: messenger)
    answerTimeZone(through: messenger)
    statusIcon = StatusIcon(messenger: messenger)
    shortcut = GlobalShortcut(messenger: messenger)
    loginItem = LoginItem(messenger: messenger, defaults: .standard)
  }

  private func configureWindow() {
    let engine = MainWindowEngine(name: "io.flutter", project: nil, allowHeadlessExecution: false)
    let states = WindowStateReporter(messenger: engine.binaryMessenger)
    states.follow(self, as: WindowStates.main)
    self.states = states
    isExcludedFromWindowsMenu = true
    let flutterViewController = MainViewController(engine: engine, nibName: nil, bundle: nil)
    let views = AppViews(engine: engine, states: states)
    flutterViewController.views = views
    contentViewController = flutterViewController
    contentMinSize = NSSize(width: 420, height: 480)
    let visible = screen?.visibleFrame.size ?? frame.size
    setContentSize(NSSize(width: min(1180, visible.width), height: min(780, visible.height - 48)))
    center()
    setFrameAutosaveName("Apollo")
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(willEnterFullScreen),
      name: NSWindow.willEnterFullScreenNotification,
      object: self
    )

    let plugins = WindowPlugins(flutterViewController)
    self.plugins = plugins
    RegisterGeneratedPlugins(registry: plugins)
    let messenger = engine.binaryMessenger
    connectServices(messenger: messenger, views: views)
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    let channel = FlutterMethodChannel(name: "apollo/window", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      NSApp.activate(ignoringOtherApps: true)
      makeKeyAndOrderFront(nil)
      result(nil)
    case "setTitleBar":
      guard let style = call.arguments as? [String: Any],
        let background = style["background"] as? Int,
        let dark = style["dark"] as? Bool
      else {
        result(
          FlutterError(code: "invalid_style", message: "Invalid title bar style", details: nil))
        return
      }
      setTitleBar(background: background, dark: dark)
      result(nil)
    default:
      ApolloMethodNotImplemented(result)
    }
  }

  private func setTitleBar(background: Int, dark: Bool) {
    appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    backgroundColor = NSColor(
      srgbRed: CGFloat((background >> 16) & 0xFF) / 255,
      green: CGFloat((background >> 8) & 0xFF) / 255,
      blue: CGFloat(background & 0xFF) / 255,
      alpha: 1
    )
  }
}
