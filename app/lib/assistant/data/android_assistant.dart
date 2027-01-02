import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/chat/domain/approval_rules.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const AssistantSystem androidSystem = (
  name: 'Android',
  device: 'device',
  gesture: 'Hold the power button',
  hasDefaultAssistant: true,
  pointing: 'taps',
  microphoneHelp: 'Allow it under Permissions in Android’s settings.',
  bubbleHelp: 'Allow “Display over other apps” in Android’s settings.',
  deviceControl: (
    name: 'Mobile control',
    help: 'Turn on Apollo in Android’s accessibility settings.',
  ),
  screenAccess: null,
);

final class AndroidAssistant(
  final MethodChannel _channel, {
  required final AndroidControlPlatform _control,
}) implements AssistantPlatform, BubbleHandover, BubbleRoom {
  late final _events = StreamController<AssistantEvent>.broadcast(
    sync: true,
    onListen: () => _channel.setMethodCallHandler(_receive),
    onCancel: () => _channel.setMethodCallHandler(null),
  );

  /// The buttons that Android already has for the call that is on.
  List<CallButton>? _sentButtons;

  @override
  AssistantSystem get system => androidSystem;

  @override
  BubbleHandover get handover => this;

  @override
  BubbleRoom get room => this;

  @override
  Stream<AssistantEvent> get events => _events.stream;

  @override
  Future<AssistantState> state() => _invokeState('state');
  @override
  Future<AssistantState> openAssistantSettings() =>
      _invokeState('openAssistantSettings');
  @override
  Future<AssistantState> requestScreenAccess() =>
      _invokeState('requestScreenAccess');
  @override
  Future<MicrophonePermission> requestMicrophone() async {
    final permission = MicrophonePermission.values
        .asNameMap()[await _invoke('requestMicrophone')];
    return permission ?? (throw AssistantFailure.failed);
  }

  @override
  Future<bool> canShowBubble() => _invokeBool('canShowBubble');
  @override
  Future<bool> requestBubble() => _invokeBool('requestBubble');

  @override
  Future<void> openMicrophoneSettings() => _invoke('openAppSettings');

  @override
  Future<void> openScreenSettings() => _invoke('openAppSettings');

  /// Hermes and Pilot use the device through the same accessibility service.
  @override
  Future<void> openControlSettings() async {
    try {
      await _control.openAccessibilitySettings();
    } on AndroidControlFailure {
      throw AssistantFailure.failed;
    }
  }

  @override
  Future<void> render(AssistantFrame frame) async {
    final AssistantFrame(:seat, :live, :isChatOn, :approval) = frame;
    final buttons = live == null
        ? null
        : callButtons(isChatOn: isChatOn, isMuted: !live.hearsUser);
    final hasNewButtons = !listEquals(buttons, _sentButtons);
    _sentButtons = buttons;
    final arguments = {
      'mood': frame.mood.name,
      'appearance': frame.appearance.name,
      'coversNavigationBar': frame.reachesBottomEdge,
      'title': frame.title,
      'keepsBubble': frame.keepsBubble,
      'seat': seat == null ? null : _placeMap(seat),
      'live': live == null
          ? null
          : {
              'look': live.look.name,
              'isMuted': live.isMuted,
              'isOnHold': live.isOnHold,
              'isHermesWorking': live.isHermesWorking,
              'description': callDescription(live),
            },
      if (buttons != null && hasNewButtons)
        'side': {
          'buttons': [
            for (final button in buttons)
              {
                'gesture': button.gesture.name,
                'label': button.label,
                'isOn': button.isOn,
              },
          ],
          'tap': callTapLabel(isChatOn: isChatOn),
          'drop': callDropLabel,
        },
      'isChatOn': isChatOn,
      'approval': approval == null ? null : _approval(approval),
    };
    try {
      await _invoke('render', arguments);
    } on AssistantFailure {
      _sentButtons = null;
      rethrow;
    }
  }

  Map<String, double> _placeMap(OrbPlace place) => {
    'centerX': place.centerX,
    'centerY': place.centerY,
    'diameter': place.diameter,
  };

  Map<String, Object?> _approval(LiveApproval approval) {
    final prompt = approval.prompt;
    final reason = approvalReason(prompt);
    return {
      'id': approval.promptId,
      'question': approvalQuestion,
      'command': visibleCommand(prompt.command),
      'reason': reason == null ? null : '$approvalReasonLabel: $reason',
      'deadline': approvalDeadline(prompt),
      'error': approval.error,
      'isSubmitting': approval.isSubmitting,
      'tooLong': approvalTooLong,
      'openChat': approvalOpenChat,
      'lines': [
        for (final line in approvalLines(prompt.actions))
          [
            for (final action in line)
              {
                'id': action.choice,
                'label': action.label,
                'style': action.style.name,
                'needsWholeCommand': needsWholeCommand(action),
              },
          ],
      ],
    };
  }

  @override
  Future<void> showLoudness(CallLoudness loudness) =>
      _invoke('showLoudness', {'user': loudness.user, 'voice': loudness.voice});

  @override
  Future<AssistantEntrance> enter() async {
    if (await _invoke('enter') case {
      'bubble': final int bubble,
      'from': final Map<Object?, Object?>? from,
    }) {
      return (bubble: bubble, from: _place(from));
    }
    throw AssistantFailure.failed;
  }

  OrbPlace? _place(Map<Object?, Object?>? place) => switch (place) {
    {
      'centerX': final double centerX,
      'centerY': final double centerY,
      'diameter': final double diameter,
    } =>
      (centerX: centerX, centerY: centerY, diameter: diameter),
    _ => null,
  };

  @override
  Future<void> takeOver() => _invoke('takeOver');

  @override
  Future<void> showFlight(OrbPlace place, {required bool isLanded}) =>
      _invoke('showFlight', _placeMap(place));

  @override
  Future<void> giveBack() => _invoke('giveBack');

  @override
  Future<void> keepFree(List<ViewPart> parts) => _invoke('keepFree', [
    for (final part in parts) [part.left, part.top, part.right, part.bottom],
  ]);

  @override
  Future<void> touchBubble() => _invoke('touchBubble');

  @override
  Future<void> close() => _invoke('close');

  @override
  Future<void> dismiss() => _invoke('dismiss');

  @override
  Future<void> openSheet() => _invoke('openSheet');
  @override
  Future<void> openApp() => _invoke('openApp');

  @override
  Future<void> showMessage(String text) => _invoke('showMessage', text);

  @override
  Future<bool> openLink(Uri uri) async =>
      await _invoke('openLink', uri.toString()) == true;

  @override
  Future<ScreenCapture> capture() async {
    try {
      final result = await _channel.invokeMethod<Object?>('capture');
      if (result case {'image': final Uint8List image, 'app': final String? app}
          when image.isNotEmpty) {
        return (image: image, app: app);
      }
      throw ScreenCaptureFailure.failed;
    } on PlatformException catch (error) {
      throw ScreenCaptureFailure.values.asNameMap()[error.code] ??
          ScreenCaptureFailure.failed;
    }
  }

  Future<void> _receive(MethodCall call) async {
    switch ((call.method, call.arguments)) {
      case (
        'opened',
        {
          'resume': final bool resume,
          'startsOver': final bool startsOver,
          'isInApp': final bool isInApp,
          'chat': final String? chat,
        },
      ):
        _reportOpening(resume, startsOver, chat, isInApp: isInApp);
      case ('leaving', final Map<Object?, Object?> place):
        if (_place(place) case final bubble?) {
          _events.add(AssistantLeaving(bubble));
        }
      case ('closed', null):
        _events.add(const AssistantClosed());
      case ('dismissed', null):
        _events.add(const AssistantDismissed());
      case ('gesture', final String name):
        final gesture = BubbleGesture.values.asNameMap()[name];
        if (gesture != null) _events.add(BubbleTouched(gesture));
      case ('approval', {'id': final String id, 'choice': final String choice}):
        _events.add(ApprovalAnswered(promptId: id, choice: choice));
    }
  }

  void _reportOpening(
    bool resume,
    bool startsOver,
    String? chat, {
    required bool isInApp,
  }) {
    _events.add(
      AssistantOpened(
        resume: resume,
        startsOver: startsOver,
        conversationId:
            chat != null &&
                (chat == inboxConversationId || isValidConversationId(chat))
            ? chat
            : null,
        isInApp: isInApp,
      ),
    );
  }

  Future<AssistantState> _invokeState(String method) async {
    final result = await _invoke(method);
    if (result case {
      'selected': final bool selected,
      'screenAccess': final String screenAccess && ('granted' || 'needed'),
      'microphone': final String microphone && ('granted' || 'needed'),
    }) {
      if (result case {'dismissed': true}) {
        _events.add(const AssistantDismissed());
      }
      if (result case {
        'resume': final bool resume,
        'startsOver': final bool startsOver,
        'chat': final String? chat,
        'isInApp': final bool isInApp,
      }) {
        _reportOpening(resume, startsOver, chat, isInApp: isInApp);
      }
      return (
        selected: selected,
        screenAccess: screenAccess == 'granted',
        microphone: microphone == 'granted',
      );
    }
    throw AssistantFailure.failed;
  }

  Future<bool> _invokeBool(String method) async =>
      switch (await _invoke(method)) {
        final bool result => result,
        _ => throw AssistantFailure.failed,
      };

  Future<Object?> _invoke(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on PlatformException {
      throw AssistantFailure.failed;
    }
  }
}
