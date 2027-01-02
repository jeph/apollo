import 'package:apollo/chat/domain/approval_rules.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (command, visible) in [
    ('cat \u202Etxt.exe\u200B', 'cat <U+202E>txt.exe<U+200B>'),
    ("ls\r\nrm\t-r 'שלום' 🚋", "ls<U+000D>\nrm\t-r 'שלום' 🚋"),
    ('a\u2028b\u2029c\u0000', 'a<U+2028>b<U+2029>c<U+0000>'),
    ('rm \u{E0001}x', 'rm <U+E0001>x'),
  ]) {
    test('should show what hides or reorders a part of $visible', () {
      expect(visibleCommand(command), visible);
    });
  }

  test('should put only two secondary actions in one line', () {
    ChatPromptAction action(String choice, ChatPromptActionStyle style) =>
        ChatPromptAction(label: choice, choice: choice, style: style);
    final once = action('once', ChatPromptActionStyle.primary);
    final session = action('session', ChatPromptActionStyle.secondary);
    final always = action('always', ChatPromptActionStyle.secondary);
    final never = action('never', ChatPromptActionStyle.secondary);
    final deny = action('deny', ChatPromptActionStyle.danger);

    expect(approvalLines([once, session, always, never, deny]), [
      [once],
      [session, always],
      [never],
      [deny],
    ]);
  });
}
