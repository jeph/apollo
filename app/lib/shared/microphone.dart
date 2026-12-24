enum MicrophoneUse { live, voiceMessage }

/// Decides who may record. The app has one, and everything that records asks
/// it first.
final class Microphone {
  final _claims = <MicrophoneClaim>{};

  /// Returns null while Live and [use] would record together. Voice messages
  /// may overlap, because an earlier one can still be closing.
  MicrophoneClaim? claim(MicrophoneUse use) {
    final taken = use == MicrophoneUse.live
        ? _claims.isNotEmpty
        : _claims.any((claim) => claim._use == MicrophoneUse.live);
    if (taken) return null;
    final claim = MicrophoneClaim._(_claims, use);
    _claims.add(claim);
    return claim;
  }
}

final class MicrophoneClaim {
  const new _(this._claims, this._use);

  final Set<MicrophoneClaim> _claims;
  final MicrophoneUse _use;

  void release() => _claims.remove(this);
}
