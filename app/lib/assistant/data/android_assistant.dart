import 'dart:async';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/bubble_approval.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:flutter/services.dart';

final class AndroidAssistant implements AssistantPlatform {
  new(this._channel);

  final MethodChannel _channel;
  late final _events = StreamController<AssistantEvent>.broadcast(
    sync: true,
    onListen: () => _channel.setMethodCallHandler(_receive),
    onCancel: () {
      _channel.setMethodCallHandler(null);
      _openingReported = false;
    },
  );
  var _openingReported = false;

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
  Future<void> openAppSettings() => _invoke('openAppSettings');

  @override
  Future<void> render({
    required AssistantMood mood,
    required AppearanceMode appearance,
    required bool coversNavigationBar,
    required String? title,
    required bool keepsBubble,
    required OrbPlace? seat,
    required BubbleLook? live,
    required BubbleApproval? approval,
    required ScreenSharing? sharing,
  }) => _invoke('render', {
    'mood': mood.name,
    'appearance': appearance.name,
    'coversNavigationBar': coversNavigationBar,
    'title': title,
    'keepsBubble': keepsBubble,
    'seat': seat == null ? null : _placeMap(seat),
    'live': live == null
        ? null
        : {'look': live.look.name, 'isHermesWorking': live.isHermesWorking},
    'approval': approval == null ? null : _approval(approval),
    'sharing': sharing == null ? null : _sharing(sharing),
  });

  Map<String, double> _placeMap(OrbPlace place) => {
    'centerX': place.centerX,
    'centerY': place.centerY,
    'diameter': place.diameter,
  };

  Map<String, Object?> _sharing(ScreenSharing sharing) {
    final problem = sharing is NotSharing ? sharing.problem : null;
    return {
      'state': switch (sharing) {
        NotSharing() => 'off',
        AskingToShare() => 'asking',
        Sharing() => 'on',
      },
      'problem': switch (problem) {
        null => null,
        SharingProblem.unavailable => 'Couldn’t share. Try again',
        SharingProblem.usedUp => 'Your ChatGPT plan can’t read the screen now',
        SharingProblem.notSignedIn => 'Hermes isn’t signed in to ChatGPT',
        SharingProblem.pluginTooOld => 'Sharing needs a newer Hermes',
        SharingProblem.screenshot => 'Your screenshot ended it. Share again',
      },
      'canRetry':
          problem == SharingProblem.unavailable ||
          problem == SharingProblem.screenshot,
    };
  }

  Map<String, Object?> _approval(BubbleApproval approval) {
    final prompt = approval.prompt;
    final reason = approvalReason(prompt);
    return {
      'id': approval.promptId,
      'question': approvalQuestion,
      'command': prompt.command,
      'reason': reason == null ? null : '$approvalReasonLabel: $reason',
      'deadline': approvalDeadline(prompt),
      'error': approval.error,
      'isSubmitting': approval.isSubmitting,
      'choices': [
        for (final action in prompt.actions)
          {
            'id': action.choice,
            'label': action.label,
            'style': action.style.name,
            'needsWholeCommand': action.choice != denyApprovalChoice,
          },
      ],
    };
  }

  @override
  Future<void> showLoudness(double loudness) =>
      _invoke('showLoudness', loudness);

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
  Future<void> showFlight(OrbPlace place) =>
      _invoke('showFlight', _placeMap(place));

  @override
  Future<void> close() => _invoke('close');
  @override
  Future<void> dismiss() => _invoke('dismiss');
  @override
  Future<void> openSheet() => _invoke('openSheet');
  @override
  Future<void> openApp() => _invoke('openApp');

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
    } on MissingPluginException {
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
          'open': true,
          'chat': final String? chat,
        },
      ):
        _reportOpening(resume, startsOver, chat);
      case ('opened', {'open': false}):
        _events.add(const AssistantRequestedInApp());
      case ('closed', null):
        _openingReported = false;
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

  void _reportOpening(bool resume, bool startsOver, String? chat) {
    _openingReported = true;
    _events.add(
      AssistantOpened(
        resume: resume,
        startsOver: startsOver,
        conversationId:
            chat != null &&
                (chat == inboxConversationId || isValidConversationId(chat))
            ? chat
            : null,
      ),
    );
  }

  Future<AssistantState> _invokeState(String method) async {
    final result = await _invoke(method);
    if (result case {
      'selected': final bool selected,
      'screenAccess': final String screenAccess && ('granted' || 'needed'),
      'microphone': final String microphone && ('granted' || 'needed'),
      'open': final bool open,
    }) {
      if (result
          case {
            'resume': final bool resume,
            'startsOver': final bool startsOver,
            'chat': final String? chat,
          }
          when open && !_openingReported) {
        _reportOpening(resume, startsOver, chat);
      }
      return (
        selected: selected,
        screenAccess: screenAccess == 'granted',
        microphone: microphone == 'granted',
        open: open,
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
    } on MissingPluginException {
      throw AssistantFailure.unavailable;
    } on PlatformException catch (error) {
      throw error.code == 'unavailable'
          ? AssistantFailure.unavailable
          : AssistantFailure.failed;
    }
  }
}
