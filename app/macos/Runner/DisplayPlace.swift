import AppKit

/// Dart counts from the top left corner of a display, and AppKit from the bottom left corner of
/// the main one.
struct DisplayPlace {
  let display: String
  let point: CGPoint

  init(display: String, point: CGPoint) {
    self.display = display
    self.point = point
  }

  init?(_ value: Any?) {
    guard let value = value as? [String: Any],
      let display = value["display"] as? String,
      let left = value["x"] as? Double,
      let top = value["y"] as? Double
    else { return nil }
    self.init(display: display, point: CGPoint(x: left, y: top))
  }

  func origin(ofWindow size: CGSize, onDisplay frame: CGRect) -> CGPoint {
    CGPoint(
      x: frame.minX + point.x - size.width / 2,
      y: frame.maxY - point.y - size.height / 2
    )
  }
}

extension CGRect {
  /// This area as Dart counts, seen from the top left corner of another.
  func fromTopLeft(of other: CGRect) -> CGRect {
    CGRect(x: minX - other.minX, y: other.maxY - maxY, width: width, height: height)
  }
}

extension NSScreen {
  /// Stays the same when the display is unplugged and comes back.
  var displayID: String? {
    guard let number = displayNumber,
      let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
    else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
  }

  /// Only for the system's own functions, because it can change.
  var displayNumber: CGDirectDisplayID? {
    deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
  }

  static func named(_ display: String) -> NSScreen? {
    screens.first { $0.displayID == display }
  }
}
