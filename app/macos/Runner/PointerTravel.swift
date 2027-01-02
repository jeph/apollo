import CoreGraphics

/// Tells a movement of the mouse from one that only trembles because the desk was touched.
struct PointerTravel {
  private static let farEnough = 8.0
  private static let pause = 0.3

  private var start = CGPoint.zero
  private var lastTime = -Double.infinity

  mutating func isFar(at point: CGPoint, time: Double) -> Bool {
    defer { lastTime = time }
    if time - lastTime > Self.pause { start = point }
    guard hypot(point.x - start.x, point.y - start.y) >= Self.farEnough else { return false }
    start = point
    return true
  }
}
