import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/assistant/domain/auto_dismiss.dart';
import 'package:apollo/shared/wording.dart';
import 'package:material_ui/material_ui.dart';

String _describeTime(Duration time) => switch (time) {
  Duration(inDays: 7) => '1 week',
  Duration(:final inDays) when inDays > 0 => counted(inDays, 'day'),
  Duration(:final inHours) when inHours > 0 => counted(inHours, 'hour'),
  Duration(:final inMinutes) => counted(inMinutes, 'minute'),
};

String describeAutoDismiss(Duration? after) => after == null
    ? 'Off'
    : 'After ${_describeTime(after)} without a look or a message';

class const AutoDismissPage({
  required final Duration? selected,
  required final Future<void> Function(Duration? after) onSelected,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ApolloChoicePage<Duration?>(
    title: 'Auto-dismiss chats',
    choices: [
      (value: null, title: 'Off', description: null, picture: null),
      for (final time in autoDismissTimes)
        (
          value: time,
          title: _describeTime(time),
          description: null,
          picture: null,
        ),
    ],
    selected: selected,
    onSelected: onSelected,
    failure: 'Couldn’t save this time. Try again.',
    note:
        'A chat leaves the row above the assistant once you haven’t opened it '
        'there and nobody has written in it for this long, as if you had '
        'dragged it onto the X. It stays in All chats, and the assistant’s '
        'bubble stays on the screen. Unread chats and chats in which Hermes '
        'works or waits for your answer stay in the row.',
  );
}
