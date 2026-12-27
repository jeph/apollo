import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';
import 'package:apollo/shared/wording.dart';
import 'package:material_ui/material_ui.dart';

typedef LiveSettingsPorts = ({LiveSettings settings, LiveSetupSource setup});

const _quietMinutes = [1, 2, 5, 10, 15, 30];

class const LiveSettingsScreen({
  required final LiveSettingsPorts ports,
  required final bool isDefaultAssistant,
  super.key,
}) extends StatefulWidget {
  @override
  State<LiveSettingsScreen> createState() => _LiveSettingsScreenState();
}

class _LiveSettingsScreenState() extends State<LiveSettingsScreen> {
  late final AppLifecycleListener _lifecycle;
  LiveSetup? _setup;
  LiveSetupFailure? _failure;
  bool _isChecking = false;
  bool _isUnsaved = false;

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

  Future<void> _flipOpensInLive() async {
    final (:opensInLive, :voice, :quietTime) = _settings.preferences;
    var failed = false;
    try {
      await _settings.save((
        opensInLive: !opensInLive,
        voice: voice,
        quietTime: quietTime,
      ));
    } on Exception {
      failed = true;
    }
    if (mounted) setState(() => _isUnsaved = failed);
  }

  Future<void> _saveVoice(String voice) async {
    final (:opensInLive, voice: _, :quietTime) = _settings.preferences;
    await _settings.save((
      opensInLive: opensInLive,
      voice: voice,
      quietTime: quietTime,
    ));
    if (mounted) setState(() {});
  }

  Future<void> _saveQuietTime(Duration? quietTime) async {
    final (:opensInLive, :voice, quietTime: _) = _settings.preferences;
    await _settings.save((
      opensInLive: opensInLive,
      voice: voice,
      quietTime: quietTime,
    ));
    if (mounted) setState(() {});
  }

  Future<void> _chooseVoice(LiveSetup setup) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ApolloChoicePage(
            title: 'Voice',
            choices: [
              for (final voice in setup.voices)
                (
                  value: voice,
                  title: _voiceName(voice),
                  description: null,
                  picture: null,
                ),
            ],
            selected: _voiceOf(setup),
            onSelected: _saveVoice,
            failure: 'Couldn’t save this voice. Try again.',
            note: 'You hear it from your next Live call.',
          ),
        ),
      );

  Future<void> _chooseQuietTime() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ApolloChoicePage<Duration?>(
        title: 'Hang up when it’s quiet',
        choices: [
          for (final minutes in _quietMinutes)
            (
              value: Duration(minutes: minutes),
              title: counted(minutes, 'minute'),
              description: null,
              picture: null,
            ),
          (value: null, title: 'Never', description: null, picture: null),
        ],
        selected: _settings.preferences.quietTime,
        onSelected: _saveQuietTime,
        failure: 'Couldn’t save this time. Try again.',
        note:
            'How long nobody has to talk or type before Live hangs up, from '
            'your next call. Hermes working doesn’t count as quiet.',
      ),
    ),
  );

  /// A voice that Hermes no longer offers isn't used in calls either.
  String _voiceOf(LiveSetup setup) {
    final chosen = _settings.preferences.voice;
    return setup.voices.contains(chosen) ? chosen! : setup.defaultVoice;
  }

  @override
  Widget build(BuildContext context) => ApolloSettingsPage(
    title: 'Live',
    children: [
      ApolloGroupedCard(rows: [_signInRow(), _voiceRow()]),
      const SizedBox(height: 18),
      ApolloGroupedCard(rows: [_openInLiveRow(), _quietRow()]),
      const ApolloSettingsNote(
        'Live counts toward your ChatGPT plan. Work that Hermes does '
        'uses the model you chose for Hermes.',
      ),
    ],
  );

  Widget _signInRow() {
    final isSignedIn = _setup?.isSignedIn;
    final failure = _failure;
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
      action: !_isChecking && isSignedIn != true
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
          : _voiceName(voice),
      action: setup == null
          ? null
          : (label: 'Choose', onPressed: () => unawaited(_chooseVoice(setup))),
    );
  }

  Widget _openInLiveRow() {
    void flip() => unawaited(_flipOpensInLive());
    return ApolloSettingRow(
      icon: Icons.graphic_eq_rounded,
      title: 'Open in Live',
      description: widget.isDefaultAssistant
          ? 'Holding the power button starts talking right away'
          : 'Holding the power button starts talking right away. Make Apollo '
                'the default assistant first.',
      error: _isUnsaved ? 'Couldn’t save this setting. Try again.' : null,
      onTap: flip,
      trailing: ApolloSwitch(
        value: _settings.preferences.opensInLive,
        onChanged: (_) => flip(),
      ),
    );
  }

  Widget _quietRow() => ApolloSettingRow(
    icon: Icons.schedule_rounded,
    title: 'Hang up when it’s quiet',
    description: switch (_settings.preferences.quietTime) {
      null => 'Never',
      final time =>
        'After ${counted(time.inMinutes, 'minute')} with nobody talking',
    },
    onTap: () => unawaited(_chooseQuietTime()),
    trailing: Icon(
      Icons.chevron_right_rounded,
      color: context.apolloColors.ink2,
    ),
  );
}

/// OpenAI's voices are named by a single lowercase word.
String _voiceName(String voice) =>
    '${voice[0].toUpperCase()}${voice.substring(1)}';

String _describe(LiveSetupFailure failure) => switch (failure) {
  LiveSetupFailure.offline => 'Apollo isn’t connected to Hermes',
  LiveSetupFailure.failed => 'Couldn’t ask Hermes about ChatGPT',
};
