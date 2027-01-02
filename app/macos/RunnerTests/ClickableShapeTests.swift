import CoreGraphics
import Testing

struct ClickableShapeTests {
  private let pipAndButton = ClickableShape([
    ["left": 48.0, "top": 68.0, "width": 64.0, "height": 64.0, "cornerRadius": 32.0],
    ["left": 140.0, "top": 80.0, "width": 40.0, "height": 40.0, "cornerRadius": 20.0],
  ])

  @Test("should leave a click where it is when it is in the shape")
  func inside() {
    #expect(pipAndButton?.nearest(to: CGPoint(x: 52, y: 100)) == CGPoint(x: 52, y: 100))
  }

  @Test("should put a click that the window left behind into the nearest part")
  func beside() throws {
    let point = try #require(pipAndButton?.nearest(to: CGPoint(x: 134, y: 86)))

    #expect(hypot(point.x - 160, point.y - 100) < 20)
  }

  @Test("should refuse an area without a size")
  func incomplete() {
    #expect(ClickableShape([["left": 48, "top": 68]]) == nil)
  }
}
