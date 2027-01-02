/// In pixels.
typedef PictureSize = ({int width, int height});

enum ScreenShareFailure implements Exception {
  /// The system doesn't let Apollo see the screen. It may just have asked the
  /// user for the first time.
  refused,

  /// The user ended it in the system's own menu.
  stopped,
  failed,
}

/// Shows Skydive one display. Apollo's own windows are left out, except the
/// floating ones that may be in pictures.
abstract interface class ScreenShare() {
  /// How large the display itself is.
  Future<PictureSize> sizeOf(String display);

  /// Returns the ID of a WebRTC video track once the first picture is there.
  /// The system asks the user meanwhile, so this can take a while. Throws a
  /// [ScreenShareFailure], also when [stop] comes first.
  Future<String> start(String display, PictureSize size);

  /// Sends a picture soon, even if nothing changes on the screen.
  Future<void> sendSoon();

  /// Why it ended without [stop].
  Stream<ScreenShareFailure> get ends;

  Future<void> stop();
}

/// More than that, and Skydive hangs up without a word.
const _maxBlocks = 16384;
const _blockEdge = 16;

/// The largest picture of a [display] that Skydive takes. Video needs even
/// edges.
PictureSize pictureFor(PictureSize display) {
  var width = display.width - display.width % 2;
  while (true) {
    final height = width * display.height ~/ display.width;
    final picture = (width: width, height: height - height % 2);
    if (_blocks(picture) <= _maxBlocks) return picture;
    width -= 2;
  }
}

int _blocks(PictureSize size) =>
    (size.width / _blockEdge).ceil() * (size.height / _blockEdge).ceil();
