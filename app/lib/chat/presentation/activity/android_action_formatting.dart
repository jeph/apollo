import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';

typedef AndroidStep = ({
  ActivityStepStatus status,
  String title,
  String? error,
});

/// `attempt` completes "Couldn’t …" and "Tried to …".
///
/// The app in a result is the one in front afterwards, so steps that may open
/// another app leave it out.
typedef _Wording = ({String running, String done, String attempt});

typedef _Describe = _Wording Function(
  Map<String, Object?> arguments,
  String? target,
  String? app,
);

final _wordings = <String, _Describe>{
  mobileOpenAppToolName: (arguments, _, app) => _openWording(arguments, app),
  mobileTapToolName: (arguments, target, _) =>
      _tapWording(arguments['gesture'], target),
  mobileTypeToolName: (arguments, _, app) => _typeWording(
    _readText(arguments['text']),
    arguments['submit'] == true ? '' : _in(app),
  ),
  mobileScrollToolName: (arguments, _, app) =>
      _scrollWording(arguments['direction'], _in(app)),
  mobileSwipeToolName: (_, _, app) =>
      (running: 'Swiping', done: 'Swiped${_in(app)}', attempt: 'swipe'),
  mobilePinchToolName: (arguments, _, app) =>
      _pinchWording(arguments['scale'], arguments['rotation'], _in(app)),
  mobilePressKeyToolName: (arguments, _, _) => _keyWording(arguments['key']),
  mobilePerformActionToolName: (arguments, target, _) =>
      _performWording(_readText(arguments['action']), target),
};

final _bidiControls = RegExp('[\u202A-\u202E\u2066-\u2069]');

bool isAndroidControlTool(String? toolName) => _wordings.containsKey(toolName);

AndroidStep describeAndroidStep({
  required String? toolName,
  required ActivityStepStatus status,
  required Map<String, Object?> arguments,
  required Map<String, Object?> result,
}) {
  final describe = _wordings[toolName]!;
  final wording = describe(
    arguments,
    _readText(result['target']),
    _readText(result['app']),
  );
  if (status == ActivityStepStatus.running) {
    return (status: status, title: wording.running, error: null);
  }
  if (status == ActivityStepStatus.completed && !result.containsKey('error')) {
    return (status: status, title: wording.done, error: null);
  }
  final reason = result[stepFieldReason];
  final lead = _mayHaveBeenDone(reason) ? 'Tried to' : 'Couldn’t';
  return (
    status: ActivityStepStatus.failed,
    title: '$lead ${wording.attempt}',
    error: _describeFailure(reason),
  );
}

String _in(String? app) => app == null ? '' : ' in $app';

_Wording _openWording(Map<String, Object?> arguments, String? openedApp) {
  if (_readText(arguments['link']) case final link?) {
    final host = _readText(Uri.tryParse(link)?.host) ?? 'a link';
    return (
      running: 'Opening $host',
      done: 'Opened $host${_in(openedApp)}',
      attempt: 'open $host',
    );
  }
  final app = _readText(arguments['app']) ?? 'an app';
  return (
    running: 'Opening $app',
    done: 'Opened ${openedApp ?? app}',
    attempt: 'open $app',
  );
}

_Wording _tapWording(Object? gesture, String? target) {
  final what = target == null ? '' : ' $target';
  return switch (gesture) {
    'double_tap' => (
      running: 'Double-tapping',
      done: 'Double-tapped$what',
      attempt: 'double-tap',
    ),
    'long_press' => (
      running: 'Long-pressing',
      done: 'Long-pressed$what',
      attempt: 'long-press',
    ),
    _ => (running: 'Tapping', done: 'Tapped$what', attempt: 'tap'),
  };
}

_Wording _typeWording(String? text, String inApp) => (
  running: 'Typing',
  done: text == null ? 'Typed$inApp' : 'Typed “$text”$inApp',
  attempt: 'type',
);

_Wording _scrollWording(Object? direction, String inApp) {
  final way = switch (direction) {
    'up' || 'down' || 'left' || 'right' => ' $direction',
    _ => '',
  };
  return (
    running: 'Scrolling$way',
    done: 'Scrolled$way$inApp',
    attempt: 'scroll$way',
  );
}

_Wording _pinchWording(Object? scale, Object? rotation, String inApp) {
  final zoom = switch (scale) {
    num() when scale > 1 => ' in',
    num() when scale < 1 => ' out',
    _ => null,
  };
  final isRotated = rotation is num && rotation != 0;
  if (zoom == null) {
    return isRotated
        ? (running: 'Rotating', done: 'Rotated$inApp', attempt: 'rotate')
        : (running: 'Pinching', done: 'Pinched$inApp', attempt: 'pinch');
  }
  if (!isRotated) {
    return (
      running: 'Zooming$zoom',
      done: 'Zoomed$zoom$inApp',
      attempt: 'zoom$zoom',
    );
  }
  return (
    running: 'Zooming$zoom and rotating',
    done: 'Zoomed$zoom and rotated$inApp',
    attempt: 'zoom$zoom and rotate',
  );
}

_Wording _keyWording(Object? key) => switch (key) {
  'back' => (running: 'Going back', done: 'Went back', attempt: 'go back'),
  'home' => (running: 'Going home', done: 'Went home', attempt: 'go home'),
  'recents' => _panelWording('recent apps'),
  'notifications' => _panelWording('notifications'),
  'quick_settings' => _panelWording('quick settings'),
  'enter' => (
    running: 'Pressing Enter',
    done: 'Pressed Enter',
    attempt: 'press Enter',
  ),
  _ => (
    running: 'Pressing a key',
    done: 'Pressed a key',
    attempt: 'press a key',
  ),
};

_Wording _panelWording(String panel) =>
    (running: 'Opening $panel', done: 'Opened $panel', attempt: 'open $panel');

_Wording _performWording(String? action, String? target) {
  final where = target == null ? '' : ' on “$target”';
  final name = action == null ? 'an action' : '“$action”';
  return (
    running: 'Choosing $name',
    done: '${action ?? 'Chose an action'}$where',
    attempt: 'choose $name',
  );
}

String? _readText(Object? value) {
  if (value is! String) return null;
  final text = deriveMessagePreview(value.replaceAll(_bidiControls, ''));
  return text.isEmpty ? null : text;
}

bool _mayHaveBeenDone(Object? reason) => switch (reason) {
  'interrupted' || 'timed_out' || 'disconnected' => true,
  _ => false,
};

/// The tool's own error text is advice for the model, not for the user.
String _describeFailure(Object? reason) => switch (reason) {
  'closed' =>
    'Hermes can only use your device while it works on something you asked in '
        'the assistant. It stops when you dismiss the bubble, open Apollo or '
        'lock your device.',
  'stopped' =>
    'You tapped Stop. Hermes can use your device again when you ask something '
        'new.',
  'off' =>
    'Mobile control isn’t set up on the device you asked from. You can '
        'change that in its Settings, under Assistant.',
  'expired' => 'This waited too long, so it wasn’t done.',
  'forbidden' => 'Apollo never lets Hermes do this, to keep you safe.',
  'stale' => 'The screen changed before Hermes could do this.',
  'not_found' => 'Hermes couldn’t find what it was looking for on your device.',
  'failed' => 'Your device couldn’t do this.',
  'interrupted' =>
    'This was cut short, so it may or may not have been done. Check your '
        'device to be sure.',
  'unavailable' =>
    'Hermes couldn’t reach your device. Ask again in the assistant on the '
        'device it should use.',
  'timed_out' =>
    'Your device didn’t answer in time, so this may or may not have been done. '
        'Check your device to be sure.',
  'disconnected' =>
    'The connection to your device was lost, so this may or may not have been '
        'done. Check your device to be sure.',
  _ => 'Hermes couldn’t do this on your device.',
};
