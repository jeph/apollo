import CoreGraphics
import Testing

struct PointerTravelTests {
  @Test("should ignore a mouse that trembles in place")
  func trembling() {
    var travel = PointerTravel()

    let seen = (0..<40).map { step in
      travel.isFar(at: CGPoint(x: 100 + Double(step % 2) * 3, y: 200), time: Double(step) / 60)
    }

    #expect(!seen.contains(true))
  }

  @Test("should notice a slow movement once it has come far enough")
  func slowMovement() {
    var travel = PointerTravel()

    let seen = (0..<12).map { step in
      travel.isFar(at: CGPoint(x: 100 + Double(step), y: 200), time: Double(step) / 10)
    }

    #expect(seen.firstIndex(of: true) == 8)
  }

  @Test("should not add up nudges with long pauses between them")
  func nudges() {
    var travel = PointerTravel()

    let seen = (0..<10).map { step in
      travel.isFar(at: CGPoint(x: 100 + Double(step) * 5, y: 200), time: Double(step))
    }

    #expect(!seen.contains(true))
  }

  @Test("should not take the way that Apollo moved the pointer for the user's")
  func afterApollo() {
    var travel = PointerTravel()
    _ = travel.isFar(at: CGPoint(x: 100, y: 200), time: 1)

    let isFar = travel.isFar(at: CGPoint(x: 900, y: 600), time: 5)

    #expect(!isFar)
  }
}
