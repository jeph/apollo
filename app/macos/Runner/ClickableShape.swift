import AppKit

/// Where a floating window takes clicks, from its top left corner.
struct ClickableShape {
  private struct Area {
    let rect: CGRect
    let cornerRadius: Double

    var path: NSBezierPath {
      NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    }

    /// The nearest point to `point` that is surely inside, also near a round corner.
    func nearest(to point: CGPoint) -> CGPoint {
      guard !path.contains(point) else { return point }
      let corner = cornerRadius * (1 - 0.5.squareRoot())
      let inside = rect.insetBy(dx: corner, dy: corner)
      return CGPoint(
        x: min(max(point.x, inside.minX), inside.maxX),
        y: min(max(point.y, inside.minY), inside.maxY)
      )
    }
  }

  private let areas: [Area]

  var isEmpty: Bool { areas.isEmpty }

  init?(_ value: Any?) {
    guard let values = value as? [[String: Double]] else { return nil }
    var areas: [Area] = []
    for value in values {
      guard let left = value["left"], let top = value["top"],
        let width = value["width"], let height = value["height"],
        let cornerRadius = value["cornerRadius"]
      else { return nil }
      areas.append(
        Area(
          rect: CGRect(x: left, y: top, width: width, height: height),
          cornerRadius: cornerRadius
        ))
    }
    self.areas = areas
  }

  func fill() {
    for area in areas { area.path.fill() }
  }

  func nearest(to point: CGPoint) -> CGPoint {
    let points = areas.map { $0.nearest(to: point) }
    return points.min {
      hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y)
    } ?? point
  }
}
