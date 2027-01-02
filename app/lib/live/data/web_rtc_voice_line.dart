import 'dart:async';

import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/data/web_rtc_library.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

const _channelName = 'oai-events';

/// The device finds a new way to the provider by itself after a change of
/// network. The offer needs no addresses, because the provider only answers.
const _connectionSettings = {
  'sdpSemantics': 'unified-plan',
  'bundlePolicy': 'max-bundle',
  'continualGatheringPolicy': 'gather_continually',
};

const Map<String, Object> _offerSettings = {
  'mandatory': {'OfferToReceiveAudio': true, 'OfferToReceiveVideo': false},
  'optional': <Object>[],
};

final class WebRtcVoiceLine._(
  final RTCPeerConnection _connection,
  final EventChannel _microphoneLoudness,
  final EventChannel _voiceLoudness,
  final Future<void> Function(bool isMuted) _muteMicrophone,
) implements VoiceLine {
  final _events = StreamController<LineEvent>();
  MediaStream? _sound;
  MediaStreamTrack? _microphone;
  RTCDataChannel? _channel;
  MediaStreamTrack? _voice;
  bool _isVoiceOn = true;

  /// [muteMicrophone] has to work before the library records, and to hold
  /// whenever it starts to record again.
  static Future<VoiceLine> open({
    required EventChannel microphoneLoudness,
    required EventChannel voiceLoudness,
    required Future<void> Function(bool isMuted) muteMicrophone,
  }) => _during('open', () async {
    await prepareWebRtc();
    final line = WebRtcVoiceLine._(
      await createPeerConnection(_connectionSettings),
      microphoneLoudness,
      voiceLoudness,
      muteMicrophone,
    );
    try {
      await line._prepare();
    } on Object {
      await line.close();
      rethrow;
    }
    return line;
  });

  @override
  Stream<LineEvent> get events => _events.stream;

  Future<void> _prepare() async {
    _connection
      ..onConnectionState = _onConnectionState
      ..onTrack = _onTrack;
    final sound = await navigator.mediaDevices.getUserMedia(const {
      'audio': true,
      'video': false,
    });
    _sound = sound;
    final microphone = sound.getAudioTracks().single;
    _microphone = microphone;
    await _connection.addTrack(microphone, sound);
    final channel = await _connection.createDataChannel(
      _channelName,
      RTCDataChannelInit(),
    );
    _channel = channel
      ..onMessage = ((message) => _report(LineMessage(message.text)))
      ..onDataChannelState = _onChannelState;
  }

  @override
  Future<String> offer() => _during('offer', () async {
    final offer = await _connection.createOffer(_offerSettings);
    await _connection.setLocalDescription(offer);
    return offer.sdp!;
  });

  @override
  Future<void> accept(String answer) => _during(
    'accept',
    () => _connection.setRemoteDescription(
      RTCSessionDescription(answer, 'answer'),
    ),
  );

  /// Turning the track off would stop recording, and then nothing is sent.
  @override
  Future<void> setMicrophoneOn({required bool isOn}) =>
      _during('mute', () => _muteMicrophone(!isOn));

  @override
  Future<void> setVoiceOn({required bool isOn}) async {
    _isVoiceOn = isOn;
    _voice?.enabled = isOn;
  }

  void _onTrack(RTCTrackEvent event) =>
      _voice = event.track..enabled = _isVoiceOn;

  @override
  Future<void> send(String message) => _during(
    'send',
    () async => await _channel?.send(RTCDataChannelMessage(message)),
  );

  @override
  Stream<double> get microphoneLevel =>
      _microphoneLoudness.receiveBroadcastStream().cast<double>();

  @override
  Stream<double> get voiceLevel =>
      _voiceLoudness.receiveBroadcastStream().cast<double>();

  @override
  Future<void> silence() async {
    _microphone?.enabled = false;
    await setVoiceOn(isOn: false);
  }

  /// Turns the track off first. The library records from the offer on, and
  /// keeps recording when a line closes that never connected.
  @override
  Future<void> close() => _during('close', () async {
    try {
      await silence();
      await _connection.dispose();
    } finally {
      unawaited(_events.close());
      await _sound?.dispose();
    }
  });

  void _onConnectionState(RTCPeerConnectionState state) {
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _report(const LineConnected());
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        _report(const LineInterrupted());
      case _:
    }
  }

  void _onChannelState(RTCDataChannelState state) {
    if (state == RTCDataChannelState.RTCDataChannelClosed) {
      _report(const LineClosed());
    }
  }

  void _report(LineEvent event) {
    if (!_events.isClosed) _events.add(event);
  }
}

/// The library throws text as well as exceptions.
Future<T> _during<T>(String step, Future<T> Function() action) async {
  try {
    return await action();
  } on String {
    throw VoiceLineException(step);
  } on PlatformException {
    throw VoiceLineException(step);
  }
}
