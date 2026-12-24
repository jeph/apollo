import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/assistant/presentation/live_voice_screen.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';
import 'package:material_ui/material_ui.dart';

typedef LiveSettingsPorts = ({LiveSettings settings, LiveSetupSource setup});

enum _Switch { opensInLive, hangsUpWhenQuiet }

class LiveSettingsScreen extends StatefulWidget {
  const new({required this.ports, required this.isDefaultAssistant, super.key});

  final LiveSettingsPorts ports;
  final bool isDefaultAssistant;

  @override
  State<LiveSettingsScreen> createState() => _LiveSettingsScreenState();
}

class _LiveSettingsScreenState extends State<LiveSettingsScreen> {
  late final AppLifecycleListener _lifecycle;
  LiveSetup? _setup;
  LiveSetupFailure? _failure;
  bool _isChecking = false;
  _Switch? _unsaved;

  LiveSettings get _settings => widget.ports.settings;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    _check();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _check() {
    if (_isChecking) return;
    setState(() => _isChecking = true);
    unawaited(_load());
  }

  Future<void> _load() async {
    LiveSetup? setup;
    LiveSetupFailure? failure;
    try {
      setup = await widget.ports.setup.load();
    } on LiveSetupFailure catch (error) {
      failure = error;
    }
    if (!mounted) return;
    setState(() {
      _isChecking = false;
      _setup = setup;
      _failure = failure;
    });
  }

  Future<void> _flip(_Switch which) async {
    final (:opensInLive, :voice, :hangsUpWhenQuiet) = _settings.preferences;
    var failed = false;
    try {
      await _settings.save((
        opensInLive: opensInLive != (which == _Switch.opensInLive),
        voice: voice,
        hangsUpWhenQuiet:
            hangsUpWhenQuiet != (which == _Switch.hangsUpWhenQuiet),
      ));
    } on Exception {
      failed = true;
    }
    if (mounted) setState(() => _unsaved = failed ? which : null);
  }

  Future<void> _saveVoice(String voice) async {
    final (:opensInLive, voice: _, :hangsUpWhenQuiet) = _settings.preferences;
    await _settings.save((
      opensInLive: opensInLive,
      voice: voice,
      hangsUpWhenQuiet: hangsUpWhenQuiet,
    ));
    if (mounted) setState(() {});
  }

  Future<void> _chooseVoice(LiveSetup setup) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => LiveVoiceScreen(
            voices: setup.voices,
            selected: _voiceOf(setup),
            onSelected: _saveVoice,
          ),
        ),
      );

  /// A voice that Hermes no longer offers isn't used in calls either.
  String _voiceOf(LiveSetup setup) {
    final chosen = _settings.preferences.voice;
    return setup.voices.contains(chosen) ? chosen! : setup.defaultVoice;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Live'),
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
          ApolloGroupedCard(rows: [_signInRow(), _voiceRow()]),
          const SizedBox(height: 18),
          ApolloGroupedCard(rows: [_openInLiveRow(), _quietRow()]),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
            child: Text(
              'Live counts toward your ChatGPT plan. Work that Hermes does '
              'uses the model you chose for Hermes.',
              textAlign: TextAlign.center,
              style: ApolloTypography.caption(context.apolloColors)
                  .copyWith(color: context.apolloColors.ink2),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _signInRow() {
    final setup = _setup;
    final isSignedIn = setup?.isSignedIn;
    final failure = _failure;
    final needsAction =
        failure != null || (setup != null && isSignedIn != true);
    return ApolloSettingRow(
      icon: Icons.chat_outlined,
      title: 'ChatGPT',
      description: _isChecking
          ? 'Checking…'
          : isSignedIn == null
          ? 'Hermes can’t tell whether it’s signed in. Live says so when it '
                'isn’t.'
          : 'Signed in on your Hermes computer',
      error: _isChecking
          ? null
          : failure != null
          ? _describe(failure)
          : isSignedIn == false
          ? 'Hermes isn’t signed in. $liveSignInHelp'
          : null,
      trailing: !_isChecking && (isSignedIn ?? false)
          ? Icon(
              Icons.check_circle_outline_rounded,
              color: context.apolloColors.accent,
            )
          : null,
      action: !_isChecking && needsAction
          ? (label: 'Check again', onPressed: _check)
          : null,
    );
  }

  Widget _voiceRow() {
    final setup = _setup;
    final voice = setup == null ? _settings.preferences.voice : _voiceOf(setup);
    return ApolloSettingRow(
      icon: Icons.volume_up_outlined,
      title: 'Voice',
      description: voice == null
          ? 'You can choose once Live is ready'
          : liveVoiceName(voice),
      action: setup == null
          ? null
          : (label: 'Choose', onPressed: () => unawaited(_chooseVoice(setup))),
    );
  }

  Widget _openInLiveRow() => _switchRow(
    _Switch.opensInLive,
    icon: Icons.graphic_eq_rounded,
    title: 'Open in Live',
    description: widget.isDefaultAssistant
        ? 'Holding the power button starts talking right away'
        : 'Holding the power button starts talking right away. Make Apollo '
              'the default assistant first.',
    value: _settings.preferences.opensInLive,
  );

  Widget _quietRow() => _switchRow(
    _Switch.hangsUpWhenQuiet,
    icon: Icons.schedule_rounded,
    title: 'Hang up when it’s quiet',
    description: 'After ${longestQuiet.inMinutes} minutes with nobody talking',
    value: _settings.preferences.hangsUpWhenQuiet,
  );

  Widget _switchRow(
    _Switch which, {
    required IconData icon,
    required String title,
    required String description,
    required bool value,
  }) {
    void flip() => unawaited(_flip(which));
    return ApolloSettingRow(
      icon: icon,
      title: title,
      description: description,
      error: _unsaved == which
          ? 'Couldn’t save this setting. Try again.'
          : null,
      onTap: flip,
      trailing: ApolloSwitch(value: value, onChanged: (_) => flip()),
    );
  }
}

String _describe(LiveSetupFailure failure) => switch (failure) {
  LiveSetupFailure.offline => 'Apollo isn’t connected to Hermes',
  LiveSetupFailure.outdated =>
    'Live needs a newer Hermes. Update Hermes and its Apollo plugin on your '
        'Hermes computer.',
  LiveSetupFailure.failed => 'Couldn’t ask Hermes about ChatGPT',
};
