import AppKit

extension NSEvent {
  /// Whether Apollo made the event itself, instead of the user.
  var isFromApollo: Bool {
    cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
  }
}
