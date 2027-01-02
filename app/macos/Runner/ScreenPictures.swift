import ScreenCaptureKit
import WebRTC

/// macOS only sends a picture when the screen changes, but Skydive waits for the next one before it
/// goes on. This repeats the latest picture while nothing changes.
final class ScreenPictures: NSObject, SCStreamOutput, @unchecked Sendable {
  /// How long after a picture it is sent again, and how long an app has to react to what was done
  /// to it.
  struct Times {
    let repeatAfter: DispatchTimeInterval
    let reaction: DispatchTimeInterval
  }

  let queue = DispatchQueue(label: "io.jeph.apollo.screen-pictures", qos: .userInteractive)
  private let times: Times
  private let source: RTCVideoSource
  private let capturer: RTCVideoCapturer
  private let timer: DispatchSourceTimer
  /// Everything below is only used on the queue.
  private var latest: CVPixelBuffer?
  private var due = DispatchTime.distantFuture
  private var waiting: CheckedContinuation<Void, Error>?
  private var end: Result<Void, Error>?
  private var isStopped = false

  init(source: RTCVideoSource, times: Times) {
    self.times = times
    self.source = source
    capturer = RTCVideoCapturer(delegate: source)
    timer = DispatchSource.makeTimerSource(queue: queue)
    super.init()
    timer.setEventHandler { [weak self] in
      self?.send(takenAt: CMClockGetTime(CMClockGetHostTimeClock()))
    }
    timer.activate()
  }

  func first() async throws {
    try await withCheckedThrowingContinuation { waiting in
      queue.async { [self] in
        if let end {
          waiting.resume(with: end)
        } else {
          self.waiting = waiting
        }
      }
    }
  }

  /// Skydive did something and waits for a picture, even if nothing changes.
  func sendSoon() {
    queue.async { [self] in schedule(min(due, .now() + times.reaction)) }
  }

  /// Not a single picture is sent once this returns, although macOS may still deliver some.
  func stop(_ error: Error = CancellationError()) {
    queue.sync {
      isStopped = true
      latest = nil
      timer.cancel()
      answer(.failure(error))
    }
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard !isStopped, let picture = sample.imageBuffer else { return }
    latest = picture
    send(takenAt: sample.presentationTimeStamp)
    answer(.success(()))
  }

  private func answer(_ result: Result<Void, Error>) {
    guard end == nil || waiting != nil else { return }
    end = result
    waiting?.resume(with: result)
    waiting = nil
  }

  /// Input events have the same clock, so they can be compared with the time of a picture.
  private func send(takenAt time: CMTime) {
    guard let latest else { return }
    let nanoseconds = time.convertScale(Int32(NSEC_PER_SEC), method: .default).value
    source.capturer(
      capturer,
      didCapture: RTCVideoFrame(
        buffer: RTCCVPixelBuffer(pixelBuffer: latest), rotation: ._0, timeStampNs: nanoseconds))
    schedule(.now() + times.repeatAfter)
  }

  private func schedule(_ time: DispatchTime) {
    due = time
    timer.schedule(deadline: time, leeway: .milliseconds(5))
  }
}
