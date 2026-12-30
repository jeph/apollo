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
  (awake: null, sleepy: _) => 'Never',
  (:final awake?, sleepy: null) => 'Sleepy after ${_minutes(awake)}',
  (:final awake?, :final sleepy?) => 'After ${_minutes(awake + sleepy)}',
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
    ),
  );

  Future<void> _chooseSleepy() => _choose(
    _timePage(
      title: 'Falls asleep',
      times: const [
        (
          value: Duration.zero,
          title: 'Right away',
          description: null,
          picture: null,
        ),
      ],
      selected: _bedtime.sleepy,
      onSelected: (sleepy) => _save((awake: _bedtime.awake, sleepy: sleepy)),
    ),
  );

  ApolloChoicePage<Duration?> _timePage({
    required String title,
    required List<ApolloChoice<Duration?>> times,
    required Duration? selected,
    required Future<void> Function(Duration? time) onSelected,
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
              description: awake == null ? 'Never' : 'After ${_minutes(awake)}',
              onTap: _chooseAwake,
            ),
            _row(
              icon: Icons.bedtime_outlined,
              title: 'Falls asleep',
              description: switch (sleepy) {
                _ when awake == null => 'Never',
                null => 'Never',
                Duration.zero => 'Right away',
                final sleepy => '${_minutes(sleepy)} after getting sleepy',
              },
              onTap: awake == null ? null : _chooseSleepy,
            ),
          ],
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
