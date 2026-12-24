import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/presentation/phone_control_explanation.dart';
import 'package:apollo/phone_control/presentation/phone_control_settings_controller.dart';
import 'package:material_ui/material_ui.dart';

class PhoneControlSection extends StatefulWidget {
  const new({
    required this.ports,
    required this.seesScreen,
    required this.onTurnOnScreen,
    super.key,
  });

  final PhoneControlSettingsPorts ports;

  /// Whether Hermes may look at the screen, which phone control needs.
  final bool seesScreen;
  final Future<void> Function() onTurnOnScreen;

  @override
  State<PhoneControlSection> createState() => _PhoneControlSectionState();
}

class _PhoneControlSectionState extends State<PhoneControlSection>
    with AutomaticKeepAliveClientMixin {
  late final PhoneControlSettingsController _controller;
  late final AppLifecycleListener _lifecycle;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = PhoneControlSettingsController(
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
    if (_controller.preferences!.enabled) {
      await _controller.turnOff();
      return;
    }
    final turnsOnScreen = !widget.seesScreen;
    final accepted = await confirmPhoneControl(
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
    final stateError = _controller.errorOf(PhoneControlRequest.loadState);
    final supported = _controller.state?.supported ?? false;
    if (!supported && stateError == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('Phone control'),
        ApolloGroupedCard(
          rows: [
            if (supported) _enabledRow(),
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
            if (supported) _confirmSensitiveRow(),
          ],
        ),
        if (supported) ...[
          const _SectionLabel('Apps Hermes can always control'),
          ApolloGroupedCard(rows: _appRows()),
        ],
      ],
    );
  }

  Widget _enabledRow() {
    final enabled = _controller.preferences?.enabled;
    final needsScreen = (enabled ?? false) && !widget.seesScreen;
    final screenError = needsScreen
        ? _controller.errorOf(PhoneControlRequest.turnOnScreen)
        : null;
    return _switchRow(
      icon: Icons.touch_app_outlined,
      title: 'Let Hermes control my phone',
      description: switch ((widget.seesScreen, needsScreen)) {
        (true, _) => 'Only while it works on what you asked in the assistant',
        (false, true) =>
          'Not working, because “Hermes can see my screen” is off',
        (false, false) => 'Also needs “Hermes can see my screen”, which is off',
      },
      error:
          _controller.errorOf(PhoneControlRequest.saveEnabled) ?? screenError,
      value: enabled,
      onToggle: _toggle,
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
        'Hermes can’t control your phone until you turn on Apollo in '
        'Android’s accessibility settings.',
    error: _controller.errorOf(PhoneControlRequest.openAccessibilitySettings),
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
    error: _controller.errorOf(PhoneControlRequest.openAppInfo),
    action: (label: 'Open App info', onPressed: _controller.openAppInfo),
  );

  Widget _confirmSensitiveRow() => _switchRow(
    icon: Icons.verified_user_outlined,
    title: 'Ask before sending, buying or deleting',
    description: 'Also in apps Hermes can always control',
    error: _controller.errorOf(PhoneControlRequest.saveConfirmSensitive),
    value: _controller.preferences?.confirmSensitive,
    onToggle: _controller.toggleConfirmSensitive,
  );

  List<Widget> _appRows() {
    final apps = _controller.apps;
    final error = _controller.errorOf(PhoneControlRequest.loadApps);
    return [
      if (error != null)
        _retryRow(icon: Icons.apps_rounded, title: 'Allowed apps', error: error)
      else if (apps == null)
        const ApolloSettingRow(icon: Icons.apps_rounded, title: 'Checking…')
      else if (apps.isEmpty)
        const ApolloSettingRow(
          icon: Icons.apps_rounded,
          title: 'No apps yet',
          description:
              'Choose “Always allow” when Hermes asks to control an app.',
        ),
      for (final app in apps ?? const <AllowedApp>[])
        ApolloSettingRow(
          key: ValueKey(app.package),
          icon: Icons.apps_rounded,
          title: app.label,
          error: _controller.errorOf(
            PhoneControlRequest.forgetApp,
            package: app.package,
          ),
          action: (
            label: 'Remove',
            onPressed: () => _controller.forgetApp(app.package),
          ),
        ),
    ];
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
    final loadError = _controller.errorOf(PhoneControlRequest.loadPreferences);
    if (loadError != null) {
      return _retryRow(icon: icon, title: title, error: loadError);
    }
    return ApolloSettingRow(
      icon: icon,
      title: title,
      description: description,
      error: error,
      onTap: value == null ? null : onToggle,
      trailing: value == null
          ? null
          : ApolloSwitch(value: value, onChanged: (_) => onToggle()),
      action: action,
    );
  }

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

class _SectionLabel extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: ApolloTypography.sectionLabel(context.apolloColors),
      ),
    ),
  );
}
