import 'dart:async';

import 'package:apollo/live/data/web_rtc_library.dart';
import 'package:apollo/pilot/data/pilot_line.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

const _framesPerSecond = 15;
const _bitsPerPixel = 4;

/// The other side reports about once a second. Hearing of a few of them soon is
/// precise enough.
const _looksAtClock = 200;
const _lookAgain = Duration(milliseconds: 50);

/// WebRTC only shows its clock by dating the reports that it gets from the
/// other side.
const _datedByWebRtc = 'remote-inbound-rtp';

final class WebRtcPilotLine._(
  final RTCPeerConnection _connection,
  final EventChannel _microphoneLoudness,
  final Future<void> Function(bool isMuted) _muteMicrophone,
) implements PilotLine {
  final _events = StreamController<PilotEvent>();
  final _clock = StreamController<Duration>();
  MediaStream? _sound;
  MediaStreamTrack? _microphone;
  RTCDataChannel? _channel;
  Timer? _watchingClock;
  bool _hasSeenClock = false;

  /// Sends the video track called [screen], which needs [prepareWebRtc]
  /// already. [muteMicrophone] has to hold whenever the library starts to
  /// record.
  static Future<PilotLine> open({
    required String screen,
    required PictureSize picture,
    required EventChannel microphoneLoudness,
    required Future<void> Function(bool isMuted) muteMicrophone,
  }) => _ask(() async {
    final line = WebRtcPilotLine._(
      await createPeerConnection(webRtcConnectionSettings),
      microphoneLoudness,
      muteMicrophone,
    );
    try {
      await line._prepare(screen, picture);
    } on Object {
      await line.close();
      rethrow;
    }
    return line;
  });

  @override
  Stream<PilotEvent> get events => _events.stream;

  @override
  Stream<Duration> get clock => _clock.stream;

  @override
  Stream<double> get microphoneLevel =>
      _microphoneLoudness.receiveBroadcastStream().cast<double>();

  Future<void> _prepare(String screen, PictureSize picture) async {
    _connection.onConnectionState = _onConnectionState;
    final sound = await navigator.mediaDevices.getUserMedia(const {
      'audio': true,
      'video': false,
    });
    _sound = sound;
    final microphone = sound.getAudioTracks().single;
    _microphone = microphone;
    // Skydive expects them in this order.
    await _connection.addTransceiver(
      track: microphone,
      init: RTCRtpTransceiverInit(
        direction: TransceiverDirection.SendRecv,
        streams: [sound],
      ),
    );
    await _sendScreen(screen, picture, sound);
    final channel = await _connection.createDataChannel(
      '',
      RTCDataChannelInit()
        ..negotiated = true
        ..id = 0,
    );
    _channel = channel
      ..onMessage = ((message) => _report(PilotMessage(message.text)))
      ..onDataChannelState = _onChannelState;
  }

  Future<void> _sendScreen(
    String screen,
    PictureSize picture,
    MediaStream stream,
  ) async {
    final transceiver = await _connection.addTransceiver(
      track: _ScreenTrack(screen),
      init: RTCRtpTransceiverInit(
        direction: TransceiverDirection.SendOnly,
        streams: [stream],
        sendEncodings: [
          RTCRtpEncoding(
            maxBitrate: _bitsPerPixel * picture.width * picture.height,
            maxFramerate: _framesPerSecond,
          ),
        ],
      ),
    );
    final sender = transceiver.sender;
    await sender.setParameters(
      sender.parameters
        ..degradationPreference = RTCDegradationPreference.MAINTAIN_RESOLUTION,
    );
  }

  @override
  Future<String> offer() => _ask(() async {
    final offer = await _connection.createOffer();
    await _connection.setLocalDescription(offer);
    return offer.sdp!;
  });

  @override
  Future<void> accept(String answer) => _ask(
    () => _connection.setRemoteDescription(
      RTCSessionDescription(answer, 'answer'),
    ),
  );

  @override
  Future<void> send(String message) => _ask(() async {
    if (_isOpen) await _channel?.send(RTCDataChannelMessage(message));
  });

  @override
  Future<void> setMicrophoneOn({required bool isOn}) =>
      _ask(() => _muteMicrophone(!isOn));

  bool get _isOpen => _channel?.state == RTCDataChannelState.RTCDataChannelOpen;

  /// Turns the track off first. The library keeps recording when a line closes
  /// that never connected.
  @override
  Future<void> close() => _ask(() async {
    _watchingClock?.cancel();
    try {
      _microphone?.enabled = false;
      await _connection.dispose();
    } finally {
      unawaited(_events.close());
      unawaited(_clock.close());
      await _sound?.dispose();
    }
  });

  void _onConnectionState(RTCPeerConnectionState state) {
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        if (_isOpen) _report(const PilotConnected());
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _report(const PilotInterrupted());
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _report(const PilotClosed());
      case _:
    }
  }

  void _onChannelState(RTCDataChannelState state) {
    switch (state) {
      case RTCDataChannelState.RTCDataChannelOpen:
        _report(const PilotConnected());
        if (!_hasSeenClock) unawaited(_watchClock(_looksAtClock));
      case RTCDataChannelState.RTCDataChannelClosed:
        _report(const PilotClosed());
      case _:
    }
  }

  Future<void> _watchClock(int looks) async {
    _hasSeenClock = true;
    final List<StatsReport> reports;
    try {
      reports = await _ask(_connection.getStats);
    } on PilotDeviceFailure {
      return;
    }
    if (_clock.isClosed) return;
    reports
        .where((report) => report.type == _datedByWebRtc)
        .map((report) => Duration(microseconds: report.timestamp.round()))
        .forEach(_clock.add);
    if (looks > 1) {
      _watchingClock = Timer(
        _lookAgain,
        () => unawaited(_watchClock(looks - 1)),
      );
    }
  }

  void _report(PilotEvent event) {
    if (!_events.isClosed) _events.add(event);
  }
}

Future<T> _ask<T>(Future<T> Function() question) =>
    askWebRtc(PilotDeviceFailure.unavailable, question);

/// Stands for a track that native code made. Only its ID is asked for.
final class _ScreenTrack(@override final String id) extends MediaStreamTrack {
  @override
  String get label => 'screen';

  @override
  String get kind => 'video';

  @override
  bool get enabled => true;

  @override
  set enabled(bool isOn) => throw UnsupportedError('The screen is always on');

  @override
  bool get muted => false;

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
