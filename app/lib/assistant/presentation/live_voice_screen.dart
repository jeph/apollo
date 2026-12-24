import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// OpenAI's voices are named by a single lowercase word.
String liveVoiceName(String voice) =>
    '${voice[0].toUpperCase()}${voice.substring(1)}';

class LiveVoiceScreen extends StatefulWidget {
  const new({
    required this.voices,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<String> voices;
  final String selected;
  final Future<void> Function(String voice) onSelected;

  @override
  State<LiveVoiceScreen> createState() => _LiveVoiceScreenState();
}

class _LiveVoiceScreenState extends State<LiveVoiceScreen> {
  late String _selected = widget.selected;
  String? _unsaved;

  Future<void> _choose(String voice) async {
    var failed = false;
    try {
      await widget.onSelected(voice);
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _unsaved = failed ? voice : null;
      if (!failed) _selected = voice;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Voice'),
      leadingWidth: 68,
      leading: Center(
        child: ApolloRoundIconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 22, 14, 24),
        children: [
          ApolloGroupedCard(rows: widget.voices.map(_row).toList()),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
            child: Text(
              'You hear it from your next Live call.',
              textAlign: TextAlign.center,
              style: ApolloTypography.caption(context.apolloColors)
                  .copyWith(color: context.apolloColors.ink2),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _row(String voice) {
    final colors = context.apolloColors;
    final isSelected = voice == _selected;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: ApolloInkWell(
          onTap: () => unawaited(_choose(voice)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          liveVoiceName(voice),
                          style: ApolloTypography.body(colors),
                        ),
                        if (voice == _unsaved)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Couldn’t save this voice. Try again.',
                              style: ApolloTypography.caption(colors)
                                  .copyWith(color: colors.alert),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    Icon(Icons.check_rounded, size: 22, color: colors.accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
