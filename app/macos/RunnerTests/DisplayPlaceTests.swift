import CoreGraphics
import Testing

struct DisplayPlaceTests {
  private let window = CGSize(width: 160, height: 100)

  @Test("should put the middle of a window at the place, counted from the top left")
  func mainDisplay() {
    let place = DisplayPlace(display: "main", point: CGPoint(x: 300, y: 200))
    let display = CGRect(x: 0, y: 0, width: 1500, height: 1000)

    let origin = place.origin(ofWindow: window, onDisplay: display)

    #expect(origin == CGPoint(x: 220, y: 750))
  }

  @Test("should count from the top left of a display that is left of the main one and lower")
  func otherDisplay() {
    let place = DisplayPlace(display: "left", point: CGPoint(x: 300, y: 200))
    let display = CGRect(x: -2000, y: -400, width: 2000, height: 1200)

    let origin = place.origin(ofWindow: window, onDisplay: display)

    #expect(origin == CGPoint(x: -1780, y: 550))
  }

  @Test("should refuse a place without a display")
  func incomplete() {
    #expect(DisplayPlace(["x": 300.0, "y": 200.0]) == nil)
  }
}
