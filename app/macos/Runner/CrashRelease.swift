import CoreGraphics
import Darwin
import Synchronization

/// Lets go of what Apollo holds when it crashes. Otherwise it would stay pressed for every app.
@MainActor
enum CrashRelease {
  /// macOS drops the events of an app that ends right after them.
  nonisolated static let pauseBeforeEnd = 0.2

  /// How long the handler may take, in case the crash has left something locked.
  nonisolated private static let longestHandling: UInt32 = 2

  private static let signals = [SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV, SIGTERM, SIGTRAP]
  nonisolated private static let capacity = 32

  // A crashed thread can't wait for the main one, or make events of its own.
  nonisolated(unsafe) private static let events =
    UnsafeMutablePointer<Unmanaged<CGEvent>>.allocate(capacity: capacity)
  nonisolated private static let count = Atomic(0)

  nonisolated private static let handler: @convention(c) (Int32) -> Void = { number in
    signal(number, SIG_DFL)
    alarm(CrashRelease.longestHandling)
    let count = CrashRelease.count.exchange(0, ordering: .acquiring)
    for index in 0..<count {
      CrashRelease.events[index].takeUnretainedValue().post(tap: .cghidEventTap)
    }
    if count > 0 { usleep(UInt32(CrashRelease.pauseBeforeEnd * 1_000_000)) }
    raise(number)
  }

  private static let install: Void = {
    for number in signals { signal(number, handler) }
  }()

  /// `releases` are for everything that is held now.
  static func prepare(_ releases: [CGEvent]) {
    let before = count.exchange(0, ordering: .relaxed)
    for index in 0..<before { events[index].release() }
    guard !releases.isEmpty else { return }
    install
    let releases = releases.prefix(capacity)
    for (index, release) in releases.enumerated() { events[index] = .passRetained(release) }
    count.store(releases.count, ordering: .releasing)
  }
}
