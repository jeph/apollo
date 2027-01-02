import Cocoa
import FlutterMacOS
import ScreenCaptureKit
import WebRTC
import flutter_webrtc

/// Makes the video of a call out of a display. Of Apollo itself, it only shows the floating
/// windows that may be in pictures.
@MainActor
final class ScreenShare: NSObject {
  private let channel: FlutterMethodChannel
  private let messenger: FlutterBinaryMessenger
  private let windows: FloatingWindows
  private var video: ScreenVideo?
  private var wakefulness: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger, windows: FloatingWindows) {
    channel = FlutterMethodChannel(name: "apollo/screen-share", binaryMessenger: messenger)
    self.messenger = messenger
    self.windows = windows
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    windows.onPicturesChanged = { [weak self] in self?.showAllowedWindows() }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "size": result((call.arguments as? String).flatMap(size))
    case "start": Task { result(await start(call.arguments)) }
    case "sendSoon":
      video?.sendSoon()
      result(nil)
    case "stop":
      stop()
      result(nil)
    default: ApolloMethodNotImplemented(result)
    }
  }

  private func size(of display: String) -> [String: Int]? {
    guard let screen = NSScreen.named(display) else { return nil }
    let size = screen.convertRectToBacking(screen.frame).size
    return ["width": Int(size.width), "height": Int(size.height)]
  }

  /// Answers with the number of the video track once the first picture is there.
  private func start(_ arguments: Any?) async -> Any? {
    stop()
    guard let arguments = arguments as? [String: Any],
      let display = (arguments["display"] as? String).flatMap(NSScreen.named)?.displayNumber,
      let width = arguments["width"] as? Int,
      let height = arguments["height"] as? Int,
      let shortestGap = arguments["shortestGap"] as? Int,
      let repeatAfter = arguments["repeatAfter"] as? Int,
      let reaction = arguments["reaction"] as? Int,
      let webRTC = FlutterWebRTCPlugin.instance(for: messenger),
      let factory = webRTC.peerConnectionFactory
    else { return Self.failure("failed") }
    let source = factory.videoSource(forScreenCast: true)
    let track = factory.videoTrack(with: source, trackId: UUID().uuidString)
    let video = ScreenVideo(
      source: source,
      shortestGap: CMTime(value: CMTimeValue(shortestGap), timescale: 1000),
      times: ScreenPictures.Times(
        repeatAfter: .milliseconds(repeatAfter), reaction: .milliseconds(reaction)),
      windows: { [windows] in windows.inPictures },
      onEnd: { [weak self] video, error in self?.ended(video, error) })
    self.video = video
    do {
      try await video.start(display: display, size: CGSize(width: width, height: height))
    } catch {
      if self.video === video { stop() }
      return Self.failure(Self.code(of: error))
    }
    // Stopped while macOS asked the user.
    guard self.video === video else { return Self.failure("failed") }
    webRTC.localTracks?[track.trackId] = LocalVideoTrack(track: track)
    video.onStop = { webRTC.localTracks?[track.trackId] = nil }
    keepDisplayAwake()
    // Skydive can ask for the text at any time from now on.
    Task.detached(priority: .utility) { await TextReader.prepare() }
    return track.trackId
  }

  private func stop() {
    video?.stop()
    video = nil
    if let wakefulness { ProcessInfo.processInfo.endActivity(wakefulness) }
    wakefulness = nil
  }

  /// The user may only watch, and has to see what Skydive does and asks.
  private func keepDisplayAwake() {
    wakefulness = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiated, .idleDisplaySleepDisabled],
      reason: "Skydive uses the screen")
  }

  private func ended(_ ended: ScreenVideo, _ error: Error) {
    guard video === ended else { return }
    stop()
    channel.invokeMethod("ended", arguments: Self.code(of: error))
  }

  private func showAllowedWindows() {
    guard let video else { return }
    Task { await video.updateWindows() }
  }

  private static func code(of error: Error) -> String {
    switch (error as? SCStreamError)?.code {
    case .userDeclined: "refused"
    case .userStopped: "stopped"
    default: "failed"
    }
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
