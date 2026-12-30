import 'dart:async';

import 'package:apollo/android_control/presentation/android_control_explanation.dart';
import 'package:apollo/android_control/presentation/android_control_settings_controller.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

class const AndroidControlSection({
  required final AndroidControlSettingsPorts ports,

  /// Whether Hermes may look at the screen, which Android control needs.
  required final bool seesScreen,
  required final Future<void> Function() onTurnOnScreen,
  super.key,
}) extends StatefulWidget {
  @override
  State<AndroidControlSection> createState() => _AndroidControlSectionState();
}

class _AndroidControlSectionState()
    extends State<AndroidControlSection>
    with AutomaticKeepAliveClientMixin {
  late final AndroidControlSettingsController _controller;
  late final AppLifecycleListener _lifecycle;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = AndroidControlSettingsController(
      widget.ports,
      saveScreenOn: () => widget.onTurnOnScreen(),
    );
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _refresh() => unawaited(_controller.refresh());

  Future<void> _toggle() async {
    if (_controller.isTurnedOn!) {
      await _controller.turnOff();
      return;
    }
    final turnsOnScreen = !widget.seesScreen;
    final accepted = await confirmAndroidControl(
      context,
      turnsOnScreen: turnsOnScreen,
      opensSettings: !_controller.state!.enabled,
    );
    if (accepted && mounted) {
      await _controller.turnOn(withScreen: turnsOnScreen);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => _content(),
    );
  }

  Widget _content() {
    final stateError = _controller.errorOf(AndroidControlRequest.loadState);
    final hasLoaded = _controller.state != null;
    if (!hasLoaded && stateError == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
          child: Semantics(
            header: true,
            child: Text(
              'Mobile control',
              style: ApolloTypography.sectionLabel(context.apolloColors),
            ),
          ),
        ),
        ApolloGroupedCard(
          rows: [
            if (hasLoaded) _enabledRow(),
            if (stateError != null)
              _retryRow(
                icon: Icons.accessibility_new_rounded,
                title: 'Accessibility',
                error: stateError,
              )
            else if (_controller.needsService) ...[
              _serviceRow(),
              _restrictedRow(),
            ],
          ],
        ),
      ],
    );
  }

  Widget _enabledRow() {
    const icon = Icons.touch_app_outlined;
    const title = 'Let Hermes control this device';
    final loadError = _controller.errorOf(AndroidControlRequest.loadChoice);
    if (loadError != null) {
      return _retryRow(icon: icon, title: title, error: loadError);
    }
    final isTurnedOn = _controller.isTurnedOn;
    final needsScreen = (isTurnedOn ?? false) && !widget.seesScreen;
    final screenError = needsScreen
        ? _controller.errorOf(AndroidControlRequest.turnOnScreen)
        : null;
    return ApolloSettingRow(
      icon: icon,
      title: title,
      description: switch ((widget.seesScreen, needsScreen)) {
        (true, _) => 'Only while it works on what you asked in the assistant',
        (false, true) =>
          'Not working, because “Hermes can see my screen” is off',
        (false, false) => 'Also needs “Hermes can see my screen”, which is off',
      },
      error:
          _controller.errorOf(AndroidControlRequest.saveChoice) ?? screenError,
      onTap: isTurnedOn == null ? null : _toggle,
      trailing: isTurnedOn == null
          ? null
          : ApolloSwitch(value: isTurnedOn, onChanged: (_) => _toggle()),
      action: needsScreen
          ? (
              label: 'Turn on screen access',
              onPressed: _controller.turnOnScreen,
            )
          : null,
    );
  }

  Widget _serviceRow() => ApolloSettingRow(
    icon: Icons.accessibility_new_rounded,
    title: 'Accessibility is off',
    description:
        'Hermes can’t control your device until you turn on Apollo in '
        'Android’s accessibility settings.',
    error: _controller.errorOf(AndroidControlRequest.openAccessibilitySettings),
    action: (
      label: 'Open settings',
      onPressed: _controller.openAccessibilitySettings,
    ),
  );

  Widget _restrictedRow() => ApolloSettingRow(
    icon: Icons.help_outline_rounded,
    title: 'Does Android say “Restricted setting”?',
    description:
        'Open App info, tap the menu at the top and choose “Allow restricted '
        'settings”. Then turn on Apollo in accessibility settings.',
    error: _controller.errorOf(AndroidControlRequest.openAppInfo),
    action: (label: 'Open App info', onPressed: _controller.openAppInfo),
  );

  Widget _retryRow({
    required IconData icon,
    required String title,
    required String error,
  }) => ApolloSettingRow(
    icon: icon,
    title: title,
    error: error,
    action: (label: 'Try again', onPressed: _refresh),
  );
}
