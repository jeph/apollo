import CoreGraphics
import Testing

struct MouseTests {
  private let display = CGRect(x: -2000, y: 200, width: 2000, height: 1200)

  @Test("should count from the top left corner of a display beside the main one")
  func inside() {
    #expect(display.spot(at: CGPoint(x: 300.5, y: 20)) == CGPoint(x: -1699.5, y: 220))
  }

  @Test("should stay on the display instead of reaching the one beside it")
  func outside() {
    #expect(display.spot(at: CGPoint(x: 2000, y: 1300)) == CGPoint(x: -1, y: 1399))
    #expect(display.spot(at: CGPoint(x: -5, y: -5)) == CGPoint(x: -2000, y: 200))
  }
}
