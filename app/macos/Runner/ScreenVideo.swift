import ScreenCaptureKit
import WebRTC

/// Hands the pictures of a display to WebRTC.
@MainActor
final class ScreenVideo: NSObject, SCStreamDelegate {
  private let pictures: ScreenPictures
  private let shortestGap: CMTime
  private let windows: () -> [CGWindowID]
  private let onEnd: (ScreenVideo, Error) -> Void
  private var stream: SCStream?
  private var display: CGDirectDisplayID = 0
  private var isStopped = false
  var onStop: () -> Void = {}

  init(
    source: RTCVideoSource, shortestGap: CMTime, times: ScreenPictures.Times,
    windows: @escaping () -> [CGWindowID],
    onEnd: @escaping (ScreenVideo, Error) -> Void
  ) {
    pictures = ScreenPictures(source: source, times: times)
    self.shortestGap = shortestGap
    self.windows = windows
    self.onEnd = onEnd
  }

  /// Returns when the first picture is there. macOS asks the user meanwhile.
  func start(display: CGDirectDisplayID, size: CGSize) async throws {
    self.display = display
    let configuration = SCStreamConfiguration()
    configuration.width = Int(size.width)
    configuration.height = Int(size.height)
    configuration.minimumFrameInterval = shortestGap
    configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    // One is kept to be sent again, and WebRTC still holds others.
    configuration.queueDepth = 6
    let filter = try await SCContentFilter.display(display, showing: windows)
    guard !isStopped else { throw CancellationError() }
    let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
    self.stream = stream
    try stream.addStreamOutput(pictures, type: .screen, sampleHandlerQueue: pictures.queue)
    try await stream.startCapture()
    // A stream can't be stopped before it has started, so that was left to do.
    guard !isStopped else {
      try? await stream.stopCapture()
      throw CancellationError()
    }
    try await pictures.first()
  }

  func updateWindows() async {
    guard let stream,
      let filter = try? await SCContentFilter.display(display, showing: windows)
    else { return }
    try? await stream.updateContentFilter(filter)
  }

  func sendSoon() {
    pictures.sendSoon()
  }

  func stop() {
    guard !isStopped else { return }
    isStopped = true
    pictures.stop()
    if let stream { Task { try? await stream.stopCapture() } }
    onStop()
  }

  nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
    Task { @MainActor in
      pictures.stop(error)
      onEnd(self, error)
    }
  }
}
