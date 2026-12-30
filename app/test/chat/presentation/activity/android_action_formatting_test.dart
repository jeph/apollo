import 'dart:convert';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ActivityStep _step(
  String toolName, {
  ActivityStepStatus status = ActivityStepStatus.completed,
  String? arguments,
  String? result,
  String? error,
}) => ActivityStep(
  stepId: 'step',
  kind: ActivityStepKind.tool,
  status: status,
  toolName: toolName,
  arguments: arguments,
  result: result,
  error: error,
);

void _expectStep(ActivityStep step, String title, ActivityStepStatus status) {
  expect(formatLiveActivityLabel(step), title);
  expect(formatCompletedStepTitle(step), title);
  expect(resolveActivityStepStatus(step), status);
  expect(activityStepIcon(step), Icons.center_focus_weak_rounded);
  expect(extractStepSummaryDetail(step), isNull);
  expect(extractStepInputSection(step), isNull);
  expect(extractStepResult(step), isNull);
}

void main() {
  group('Android actions', () {
    for (final (tool, arguments, result, running, done, failed) in [
      (
        'mobile_open_app',
        {'app': 'gmail'},
        {'app': 'Gmail', 'target': null},
        'Opening gmail',
        'Opened Gmail',
        'Couldn’t open gmail',
      ),
      (
        'mobile_open_app',
        {'link': 'https://example.com/a?token=secret'},
        {'app': 'Chrome', 'target': null},
        'Opening example.com',
        'Opened example.com in Chrome',
        'Couldn’t open example.com',
      ),
      (
        'mobile_open_app',
        {'link': 'tel:+15550100'},
        {'app': 'Phone', 'target': null},
        'Opening a link',
        'Opened a link in Phone',
        'Couldn’t open a link',
      ),
      (
        'mobile_tap',
        {'element': 4711},
        {'app': 'Gmail', 'target': 'Compose'},
        'Tapping',
        'Tapped Compose',
        'Couldn’t tap',
      ),
      (
        'mobile_tap',
        {'x': 471, 'y': 1147, 'gesture': 'double_tap'},
        {'app': 'Maps', 'target': null},
        'Double-tapping',
        'Double-tapped',
        'Couldn’t double-tap',
      ),
      (
        'mobile_tap',
        {'element': 4711, 'gesture': 'long_press'},
        {'app': 'Gmail', 'target': 'Lunch'},
        'Long-pressing',
        'Long-pressed Lunch',
        'Couldn’t long-press',
      ),
      (
        'mobile_type',
        {'text': 'invoice', 'element': 4711, 'submit': true},
        {'app': 'Gmail', 'target': 'Search in mail'},
        'Typing',
        'Typed “invoice”',
        'Couldn’t type',
      ),
      for (final direction in ['up', 'down', 'left', 'right'])
        (
          'mobile_scroll',
          {'direction': direction, 'element': 4711},
          {'app': 'Gmail', 'target': null},
          'Scrolling $direction',
          'Scrolled $direction in Gmail',
          'Couldn’t scroll $direction',
        ),
      (
        'mobile_swipe',
        {'from_x': 471, 'from_y': 1147, 'to_x': 12, 'to_y': 34},
        {'app': 'Maps', 'target': null},
        'Swiping',
        'Swiped in Maps',
        'Couldn’t swipe',
      ),
      for (final (scale, rotation, running, done, failed) in [
        (2.5, 0, 'Zooming in', 'Zoomed in', 'Couldn’t zoom in'),
        (0.5, null, 'Zooming out', 'Zoomed out', 'Couldn’t zoom out'),
        (null, -90, 'Rotating', 'Rotated', 'Couldn’t rotate'),
        (
          2,
          45,
          'Zooming in and rotating',
          'Zoomed in and rotated',
          'Couldn’t zoom in and rotate',
        ),
      ])
        (
          'mobile_pinch',
          {'scale': ?scale, 'rotation': ?rotation, 'x': 471, 'y': 1147},
          {'app': 'Maps', 'target': null},
          running,
          '$done in Maps',
          failed,
        ),
      for (final (key, running, done, failed) in [
        ('back', 'Going back', 'Went back', 'Couldn’t go back'),
        ('home', 'Going home', 'Went home', 'Couldn’t go home'),
        (
          'recents',
          'Opening recent apps',
          'Opened recent apps',
          'Couldn’t open recent apps',
        ),
        ('enter', 'Pressing Enter', 'Pressed Enter', 'Couldn’t press Enter'),
        (
          'notifications',
          'Opening notifications',
          'Opened notifications',
          'Couldn’t open notifications',
        ),
        (
          'quick_settings',
          'Opening quick settings',
          'Opened quick settings',
          'Couldn’t open quick settings',
        ),
      ])
        (
          'mobile_press_key',
          {'key': key},
          {'app': 'Gmail', 'target': null},
          running,
          done,
          failed,
        ),
      (
        'mobile_perform_action',
        {'element': 4711, 'action': 'Archive'},
        {'app': 'Gmail', 'target': 'Lunch tomorrow?'},
        'Choosing “Archive”',
        'Archive on “Lunch tomorrow?”',
        'Couldn’t choose “Archive”',
      ),
    ]) {
      test('should describe $tool with $arguments', () {
        final json = jsonEncode(arguments);
        _expectStep(
          _step(tool, status: ActivityStepStatus.running, arguments: json),
          running,
          ActivityStepStatus.running,
        );
        final completed = _step(
          tool,
          arguments: json,
          result: jsonEncode(result),
        );
        _expectStep(completed, done, ActivityStepStatus.completed);
        expect(buildStepCopyPayload(completed), '$done\n$tool');
        _expectStep(
          _step(
            tool,
            arguments: json,
            result: '{"error": "Do not retry.", "reason": "failed"}',
          ),
          failed,
          ActivityStepStatus.failed,
        );
      });
    }

    for (final (tool, running, done, failed) in [
      ('mobile_open_app', 'Opening an app', 'Opened an app', 'open an app'),
      ('mobile_tap', 'Tapping', 'Tapped', 'tap'),
      ('mobile_type', 'Typing', 'Typed', 'type'),
      ('mobile_scroll', 'Scrolling', 'Scrolled', 'scroll'),
      ('mobile_swipe', 'Swiping', 'Swiped', 'swipe'),
      ('mobile_pinch', 'Pinching', 'Pinched', 'pinch'),
      ('mobile_press_key', 'Pressing a key', 'Pressed a key', 'press a key'),
      (
        'mobile_perform_action',
        'Choosing an action',
        'Chose an action',
        'choose an action',
      ),
    ]) {
      test('should use shorter wording for $tool without usable details', () {
        for (final json in [
          null,
          '',
          '{"app": "Gm',
          '[]',
          '{}',
          for (final value in [7, ' \n'])
            jsonEncode({
              for (final key in [
                'app',
                'link',
                'target',
                'text',
                'key',
                'direction',
                'action',
                'gesture',
              ])
                key: value,
            }),
        ]) {
          _expectStep(
            _step(tool, status: ActivityStepStatus.running, arguments: json),
            running,
            ActivityStepStatus.running,
          );
          _expectStep(
            _step(tool, arguments: json, result: json),
            done,
            ActivityStepStatus.completed,
          );
          _expectStep(
            _step(
              tool,
              status: ActivityStepStatus.failed,
              arguments: json,
              result: json,
            ),
            'Couldn’t $failed',
            ActivityStepStatus.failed,
          );
        }
      });
    }

    test('should leave out only what is missing', () {
      _expectStep(
        _step('mobile_type', result: '{"app": "Gmail"}'),
        'Typed in Gmail',
        ActivityStepStatus.completed,
      );
      _expectStep(
        _step('mobile_open_app', arguments: '{"app": "Gmail"}'),
        'Opened Gmail',
        ActivityStepStatus.completed,
      );
    });

    const check = 'Check your device to be sure.';
    const unknown = 'Hermes couldn’t do this on your device.';
    for (final (reason, title, explanation) in [
      (
        'closed',
        'Couldn’t tap',
        'Hermes can only use your device while it works on something you asked '
            'in the assistant. It stops when you dismiss the bubble, open '
            'Apollo or lock your device.',
      ),
      (
        'stopped',
        'Couldn’t tap',
        'You tapped Stop. Hermes can use your device again when you ask '
            'something new.',
      ),
      (
        'off',
        'Couldn’t tap',
        'Mobile control isn’t set up on the device you asked from. You can '
            'change that in its Settings, under Assistant.',
      ),
      ('expired', 'Couldn’t tap', 'This waited too long, so it wasn’t done.'),
      (
        'forbidden',
        'Couldn’t tap',
        'Apollo never lets Hermes do this, to keep you safe.',
      ),
      (
        'stale',
        'Couldn’t tap',
        'The screen changed before Hermes could do this.',
      ),
      (
        'not_found',
        'Couldn’t tap',
        'Hermes couldn’t find what it was looking for on your device.',
      ),
      ('failed', 'Couldn’t tap', 'Your device couldn’t do this.'),
      (
        'unavailable',
        'Couldn’t tap',
        'Hermes couldn’t reach your device. Ask again in the assistant on the '
            'device it should use.',
      ),
      (
        'interrupted',
        'Tried to tap',
        'This was cut short, so it may or may not have been done. $check',
      ),
      (
        'timed_out',
        'Tried to tap',
        'Your device didn’t answer in time, so this may or may not have been '
            'done. $check',
      ),
      (
        'disconnected',
        'Tried to tap',
        'The connection to your device was lost, so this may or may not have '
            'been done. $check',
      ),
      ('future_reason', 'Couldn’t tap', unknown),
      (7, 'Couldn’t tap', unknown),
      (null, 'Couldn’t tap', unknown),
    ]) {
      test('should explain an action that failed with $reason to the user', () {
        for (final status in [
          ActivityStepStatus.completed,
          ActivityStepStatus.failed,
        ]) {
          final step = _step(
            'mobile_tap',
            status: status,
            arguments: '{"element": 4711}',
            result: jsonEncode({'error': 'Do not retry.', 'reason': reason}),
            error: 'Do not retry.',
          );
          _expectStep(step, title, ActivityStepStatus.failed);
          expect(
            buildStepCopyPayload(step),
            '$title\nmobile_tap · failed\n\nError:\n$explanation',
          );
        }
      });
    }

    test('should collapse and shorten long text without hiding the app', () {
      _expectStep(
        _step(
          'mobile_type',
          arguments: jsonEncode({'text': 'a \n\t b${'🗺' * 5000}'}),
          result: '{"app": "Gmail"}',
        ),
        'Typed “a b${'🗺' * 156}…” in Gmail',
        ActivityStepStatus.completed,
      );
    });

    test('should keep Unicode but not let it reorder the title', () {
      for (final (target, title) in [
        ('作成 👩‍👩‍👧', 'Tapped 作成 👩‍👩‍👧'),
        ('إنشاء', 'Tapped إنشاء'),
        ('\u202Eesopmoc\u202C\u2066!\u2069', 'Tapped esopmoc!'),
      ]) {
        _expectStep(
          _step('mobile_tap', result: jsonEncode({'target': target})),
          title,
          ActivityStepStatus.completed,
        );
      }
    });
  });
}
