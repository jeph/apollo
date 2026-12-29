import 'dart:async';

import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_page.dart';
import 'package:apollo/assistant/presentation/bubble_style_page.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/assistant/presentation/pip_hat_page.dart';
import 'package:apollo/assistant/presentation/pip_sleep_page.dart';
import 'package:apollo/phone_control/presentation/phone_control_section.dart';
import 'package:apollo/phone_control/presentation/phone_control_settings_controller.dart';
import 'package:material_ui/material_ui.dart';

typedef AssistantSettingsPorts = ({
  AssistantPlatform platform,
  AssistantPreferencesRepository preferences,
  AssistantBubbleRepository bubble,
  AutoDismissController autoDismiss,
  LiveSettingsPorts live,
  PhoneControlSettingsPorts phoneControl,
});

enum _Request {
  loadState,
  loadPreferences,
  openSettings,
  allowScreen,
  saveBubble,
  saveScreen,
}

const _screenRule = 'Only while it works on what you asked in the assistant';

const _bubbleRule =
    'Even if you didn’t ask anything, until you drop it on the X';

class const AssistantSettingsScreen({
  required final AssistantSettingsPorts ports,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantSettingsScreen> createState() =>
      _AssistantSettingsScreenState();
}

class _AssistantSettingsScreenState() extends State<AssistantSettingsScreen> {
  late final AppLifecycleListener _lifecycle;
  final _running = <_Request>{};
  final _errors = <_Request, String>{};
  AssistantState? _state;
  bool? _maySeeScreen;
  bool? _bubbleStays;
  BubbleStyle? _bubbleStyle;
  PipHat? _pipHat;
  PipHatRotation? _pipHatRotation;
  bool? _holidayOverride;
  PipBedtime? _pipBedtime;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _run(
    _Request request,
    Future<void> Function() action, {
    required String failure,
  }) async {
    if (!_running.add(request)) return;
    setState(() => _errors.remove(request));
    try {
      await action();
    } on Exception {
      _errors[request] = failure;
    }
    if (mounted) setState(() => _running.remove(request));
  }

  void _refresh() {
    unawaited(
      _run(_Request.loadState, () async {
        _state = await widget.ports.platform.state();
      }, failure: 'Couldn’t check Android’s settings. Try again.'),
    );
    if (_maySeeScreen != null) return;
    unawaited(
      _run(_Request.loadPreferences, () async {
        _bubbleStays = await widget.ports.bubble.isAlwaysShown();
        _bubbleStyle = await widget.ports.bubble.style();
        _pipHat = await widget.ports.bubble.pipHat();
        _pipHatRotation = await widget.ports.bubble.pipHatRotation();
        _holidayOverride = await widget.ports.bubble.overridesHatOnHolidays();
        _pipBedtime = await widget.ports.bubble.pipBedtime();
        _maySeeScreen = await widget.ports.preferences.maySeeScreen();
      }, failure: 'Couldn’t load this setting. Try again.'),
    );
  }

  Future<void> _turnOnScreen() async {
    await widget.ports.preferences.setMaySeeScreen(allowed: true);
    if (mounted) setState(() => _maySeeScreen = true);
  }

  Future<void> _openSettings() => _run(
    _Request.openSettings,
    () async => _state = await widget.ports.platform.openAssistantSettings(),
    failure:
        'Couldn’t open Android’s settings. Open them yourself and look for '
        'the default assistant app.',
  );

  Future<void> _allowScreen() => _run(_Request.allowScreen, () async {
    final state = _state = await widget.ports.platform.requestScreenAccess();
    if (state.screenAccess) return;
    _errors[_Request.allowScreen] =
        'Android didn’t allow this, so Hermes can’t see your screen.';
  }, failure: 'Couldn’t ask Android for screen access. Try again.');

  Future<void> _toggleScreen() async {
    await _run(_Request.saveScreen, () async {
      final allowed = _maySeeScreen = !_maySeeScreen!;
      try {
        await widget.ports.preferences.setMaySeeScreen(allowed: allowed);
      } on Exception {
        _maySeeScreen = !allowed;
        rethrow;
      }
    }, failure: 'Couldn’t save this setting. Try again.');
    if (mounted && _screenNeedsAccess && _state!.selected) await _allowScreen();
  }

  Future<void> _toggleBubble() => _run(_Request.saveBubble, () async {
    final stays = _bubbleStays = !_bubbleStays!;
    try {
      await widget.ports.bubble.setAlwaysShown(shown: stays);
    } on Exception {
      _bubbleStays = !stays;
      rethrow;
    }
  }, failure: 'Couldn’t save this setting. Try again.');

  Future<void> _saveAutoDismiss(Duration? after) async {
    await widget.ports.autoDismiss.choose(after);
    if (mounted) setState(() {});
  }

  Future<void> _saveStyle(BubbleStyle style) async {
    await widget.ports.bubble.setStyle(style);
    if (mounted) setState(() => _bubbleStyle = style);
  }

  Future<void> _saveHat(PipHat hat) async {
    await widget.ports.bubble.setPipHat(hat);
    if (mounted) setState(() => _pipHat = hat);
  }

  Future<PipHat> _saveHatRotation(PipHatRotation rotation) async {
    final bubble = widget.ports.bubble;
    await bubble.setPipHatRotation(rotation);
    final hat = await bubble.pipHat();
    if (mounted) {
      setState(() {
        _pipHatRotation = rotation;
        _pipHat = hat;
      });
    }
    return hat;
  }

  Future<void> _saveHolidayOverride({required bool overrides}) async {
    await widget.ports.bubble.setOverridesHatOnHolidays(overrides: overrides);
    if (mounted) setState(() => _holidayOverride = overrides);
  }

  Future<void> _saveBedtime(PipBedtime bedtime) async {
    await widget.ports.bubble.setPipBedtime(bedtime);
    if (mounted) setState(() => _pipBedtime = bedtime);
  }

  bool get _screenNeedsAccess =>
      (_maySeeScreen ?? false) && !(_state?.screenAccess ?? true);

  @override
  Widget build(BuildContext context) => ApolloSettingsPage(
    title: 'Assistant',
    children: [
      ApolloGroupedCard(
        rows: [
          _assistantRow(),
          _liveRow(),
          _bubbleRow(),
          _autoDismissRow(),
          _styleRow(),
          if ((_pipHat, _pipHatRotation, _holidayOverride)
              case (final hat?, final rotation?, final holidayOverride?)
              when _bubbleStyle == BubbleStyle.pip)
            _hatRow(hat, rotation, holidayOverride: holidayOverride),
          if (_pipBedtime case final bedtime?
              when _bubbleStyle == BubbleStyle.pip)
            _sleepRow(bedtime),
          _screenRow(),
        ],
      ),
      const ApolloSettingsNote(
        'Android doesn’t let apps ask for this role. Apollo opens the '
        'right settings page and you pick it there.',
      ),
      if (_maySeeScreen case final maySeeScreen? when _state?.selected ?? false)
        PhoneControlSection(
          ports: widget.ports.phoneControl,
          seesScreen: maySeeScreen,
          onTurnOnScreen: _turnOnScreen,
        ),
    ],
  );

  Widget _assistantRow() {
    final selected = _state?.selected ?? false;
    final loadError = _errors[_Request.loadState];
    return ApolloSettingRow(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Default assistant',
      description: 'Hold the power button to ask ${context.agentName}',
      error: loadError ?? (selected ? null : _errors[_Request.openSettings]),
      value: selected ? 'On' : null,
      action: loadError != null
          ? (label: 'Try again', onPressed: _refresh)
          : _state != null && !selected
          ? (label: 'Open settings', onPressed: _openSettings)
          : null,
    );
  }

  Widget _liveRow() => ApolloSettingRow(
    icon: Icons.graphic_eq_rounded,
    title: 'Live',
    description: 'Talk with ${context.agentName} in real time',
    onTap: () => _open(
      LiveSettingsScreen(
        ports: widget.ports.live,
        isDefaultAssistant: _state?.selected ?? false,
      ),
    ),
    trailing: _chevron,
  );

  Widget get _chevron =>
      Icon(Icons.chevron_right_rounded, color: context.apolloColors.ink2);

  Future<void> _open(Widget page) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute<void>(builder: (_) => page));

  /// Android otherwise shows a still image of the page while it opens, which is
  /// taken before the pictures of the hats have loaded.
  Future<void> _openHats(
    PipHat hat,
    PipHatRotation rotation, {
    required bool holidayOverride,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      allowSnapshotting: false,
      builder: (_) => PipHatPage(
        hat: hat,
        rotation: rotation,
        onHatSelected: _saveHat,
        onRotationChanged: _saveHatRotation,
        holidayOverride: holidayOverride,
        onHolidayOverrideChanged: _saveHolidayOverride,
      ),
    ),
  );

  Widget _bubbleRow() {
    final needsRole = (_bubbleStays ?? false) && !(_state?.selected ?? true);
    return _switchRow(
      icon: Icons.bubble_chart_outlined,
      title: 'Keep the bubble',
      description: needsRole
          ? '$_bubbleRule. Make Apollo the default assistant first.'
          : _bubbleRule,
      error: _errors[_Request.saveBubble],
      value: _bubbleStays,
      onToggle: _toggleBubble,
    );
  }

  Widget _autoDismissRow() {
    final after = widget.ports.autoDismiss.after;
    return ApolloSettingRow(
      icon: Icons.timer_outlined,
      title: 'Auto-dismiss chats',
      description: describeAutoDismiss(after),
      onTap: () =>
          _open(AutoDismissPage(selected: after, onSelected: _saveAutoDismiss)),
      trailing: _chevron,
    );
  }

  Widget _styleRow() {
    final style = _bubbleStyle;
    final loadError = _errors[_Request.loadPreferences];
    return ApolloSettingRow(
      icon: Icons.auto_awesome_outlined,
      title: 'Bubble style',
      description: style == null ? null : bubbleStyleName(style),
      error: loadError,
      onTap: style == null
          ? null
          : () =>
                _open(BubbleStylePage(selected: style, onSelected: _saveStyle)),
      trailing: style == null ? null : _chevron,
      action: loadError == null
          ? null
          : (label: 'Try again', onPressed: _refresh),
    );
  }

  Widget _hatRow(
    PipHat hat,
    PipHatRotation rotation, {
    required bool holidayOverride,
  }) => ApolloSettingRow(
    icon: Icons.checkroom_rounded,
    title: 'Pip’s hat',
    description: describePipHat(hat, rotation),
    onTap: () => _openHats(hat, rotation, holidayOverride: holidayOverride),
    trailing: _chevron,
  );

  Widget _sleepRow(PipBedtime bedtime) => ApolloSettingRow(
    icon: Icons.bedtime_outlined,
    title: 'Pip’s sleep',
    description: describePipBedtime(bedtime),
    onTap: () => _open(PipSleepPage(bedtime: bedtime, onChanged: _saveBedtime)),
    trailing: _chevron,
  );

  Widget _screenRow() {
    final error = _errors[_Request.saveScreen];
    final needsAccess = _screenNeedsAccess;
    final selected = _state?.selected ?? false;
    final refusal = needsAccess ? _errors[_Request.allowScreen] : null;
    return _switchRow(
      icon: Icons.center_focus_weak_rounded,
      title: 'Hermes can see my screen',
      description: switch ((needsAccess, selected)) {
        (false, _) => _screenRule,
        (true, true) => '$_screenRule. Android has to allow it.',
        (true, false) =>
          '$_screenRule. Make Apollo the default assistant first.',
      },
      error: error ?? refusal,
      value: _maySeeScreen,
      onToggle: _toggleScreen,
      action: needsAccess && selected
          ? (
              label: refusal == null ? 'Allow' : 'Try again',
              onPressed: _allowScreen,
            )
          : null,
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String title,
    required String description,
    required String? error,
    required bool? value,
    required VoidCallback onToggle,
    ApolloSettingAction? action,
  }) {
    final loadError = _errors[_Request.loadPreferences];
    return ApolloSettingRow(
      icon: icon,
      title: title,
      description: description,
      error: error ?? loadError,
      onTap: value == null ? null : onToggle,
      trailing: value == null
          ? null
          : ApolloSwitch(value: value, onChanged: (_) => onToggle()),
      action: loadError == null
          ? action
          : (label: 'Try again', onPressed: _refresh),
    );
  }
}
