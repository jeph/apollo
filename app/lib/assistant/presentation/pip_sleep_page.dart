import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/shared/wording.dart';
import 'package:material_ui/material_ui.dart';

const _choosableMinutes = [1, 2, 3, 5, 10, 15, 30];

String _minutes(Duration time) => counted(time.inMinutes, 'minute');

String describePipBedtime(PipBedtime bedtime) => switch (bedtime) {
  (awake: null, sleepy: _) => 'Never gets sleepy',
  (:final awake?, sleepy: null) =>
    'Sleepy after ${_minutes(awake)}, never asleep',
  (:final awake?, sleepy: Duration.zero) => 'Asleep after ${_minutes(awake)}',
  (:final awake?, :final sleepy?) =>
    'Sleepy after ${_minutes(awake)}, asleep after ${_minutes(awake + sleepy)}',
};

class const PipSleepPage({
  required final PipBedtime bedtime,
  required final Future<void> Function(PipBedtime bedtime) onChanged,
  super.key,
}) extends StatefulWidget {
  @override
  State<PipSleepPage> createState() => _PipSleepPageState();
}

class _PipSleepPageState() extends State<PipSleepPage> {
  late PipBedtime _bedtime = widget.bedtime;

  Future<void> _save(PipBedtime bedtime) async {
    await widget.onChanged(bedtime);
    if (mounted) setState(() => _bedtime = bedtime);
  }

  Future<void> _choose(ApolloChoicePage<Duration?> page) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _chooseAwake() => _choose(
    _timePage(
      title: 'Gets sleepy',
      times: const [],
      selected: _bedtime.awake,
      onSelected: (awake) => _save((awake: awake, sleepy: _bedtime.sleepy)),
      note:
          'How long nothing has to happen before Pip gets sleepy. Until '
          'then it winks, stretches or looks around now and then.',
    ),
  );

  Future<void> _chooseSleepy() => _choose(
    _timePage(
      title: 'Falls asleep',
      times: const [
        (
          value: Duration.zero,
          title: 'Right away',
          description: 'Pip skips being sleepy',
          picture: null,
        ),
      ],
      selected: _bedtime.sleepy,
      onSelected: (sleepy) => _save((awake: _bedtime.awake, sleepy: sleepy)),
      note:
          'How long Pip is sleepy before it falls asleep. Until then it '
          'yawns, rubs its eyes or nods off now and then.',
    ),
  );

  ApolloChoicePage<Duration?> _timePage({
    required String title,
    required List<ApolloChoice<Duration?>> times,
    required Duration? selected,
    required Future<void> Function(Duration? time) onSelected,
    required String note,
  }) => ApolloChoicePage(
    title: title,
    choices: [
      ...times,
      for (final minutes in _choosableMinutes)
        (
          value: Duration(minutes: minutes),
          title: counted(minutes, 'minute'),
          description: null,
          picture: null,
        ),
      (value: null, title: 'Never', description: null, picture: null),
    ],
    selected: selected,
    onSelected: onSelected,
    failure: 'Couldn’t save this time. Try again.',
    note: note,
  );

  @override
  Widget build(BuildContext context) {
    final (:awake, :sleepy) = _bedtime;
    return ApolloSettingsPage(
      title: 'Pip’s sleep',
      children: [
        ApolloGroupedCard(
          rows: [
            _row(
              icon: Icons.wb_twilight_rounded,
              title: 'Gets sleepy',
              description: awake == null
                  ? 'Never'
                  : 'After ${_minutes(awake)} at rest',
              onTap: _chooseAwake,
            ),
            _row(
              icon: Icons.bedtime_outlined,
              title: 'Falls asleep',
              description: switch (sleepy) {
                _ when awake == null => 'Never, because it doesn’t get sleepy',
                null => 'Never',
                Duration.zero => 'Right away, without being sleepy first',
                final sleepy => 'After being sleepy for ${_minutes(sleepy)}',
              },
              onTap: awake == null ? null : _chooseSleepy,
            ),
          ],
        ),
        const ApolloSettingsNote(
          'Touching Pip, a reply, work for Hermes, a Live call and changing '
          'hats wake it, and so does turning the screen off. Then it starts '
          'over.',
        ),
      ],
    );
  }

  Widget _row({
    required IconData icon,
    required String title,
    required String description,
    required Future<void> Function()? onTap,
  }) => ApolloSettingRow(
    icon: icon,
    title: title,
    description: description,
    onTap: onTap == null ? null : () => unawaited(onTap()),
    trailing: onTap == null
        ? null
        : Icon(Icons.chevron_right_rounded, color: context.apolloColors.ink2),
  );
}
