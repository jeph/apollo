import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:material_ui/material_ui.dart';

String bubbleStyleName(BubbleStyle style) => switch (style) {
  BubbleStyle.classic => 'Classic',
  BubbleStyle.pip => 'Pip',
};

String _describe(BubbleStyle style) => switch (style) {
  BubbleStyle.classic => 'A drop of liquid colors',
  BubbleStyle.pip => 'A little character that thinks, listens and waves',
};

class const BubbleStylePage({
  required final BubbleStyle selected,
  required final Future<void> Function(BubbleStyle style) onSelected,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ApolloChoicePage(
    title: 'Bubble style',
    choices: [
      for (final style in BubbleStyle.values)
        (
          value: style,
          title: bubbleStyleName(style),
          description: _describe(style),
          picture: Image.asset(
            'assets/bubbles/${style.name}.png',
            width: 60,
            excludeFromSemantics: true,
          ),
        ),
    ],
    selected: selected,
    onSelected: onSelected,
    failure: 'Couldn’t save this style. Try again.',
    note:
        'You see it in the assistant, at the edge of the screen and during '
        'Live calls.',
  );
}
