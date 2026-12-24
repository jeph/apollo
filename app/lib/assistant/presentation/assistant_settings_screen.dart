import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_voice_screen.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/assistant/presentation/voice_labels.dart';
import 'package:apollo/phone_control/presentation/phone_control_section.dart';
import 'package:apollo/phone_control/presentation/phone_control_settings_controller.dart';
import 'package:material_ui/material_ui.dart';

typedef AssistantSettingsPorts = ({
  AssistantPlatform platform,
  SpeechInput speech,
  SpeechOutput output,
  AssistantPreferencesRepository preferences,
  AssistantBubbleRepository bubble,

  /// Null while Live mode isn't offered.
  LiveSettingsPorts? live,
  PhoneControlSettingsPorts phoneControl,
});

enum _Request {
  loadState,
  loadSpeech,
  loadPreferences,
  loadVoices,
  openSettings,
  allowScreen,
  allowMicrophone,
  download,
  saveBubble,
  saveScreen,
  saveSendWhenQuiet,
  saveReadAloud,
}

const _screenRule = 'Only while it works on what you asked in the assistant';

const _bubbleRule =
    'Also after you leave Apollo. Otherwise it appears once you ask something';

class AssistantSettingsScreen extends StatefulWidget {
  const new({required this.ports, super.key});

  final AssistantSettingsPorts ports;

  @override
  State<AssistantSettingsScreen> createState() =>
      _AssistantSettingsScreenState();
}

class _AssistantSettingsScreenState extends State<AssistantSettingsScreen> {
  late final AppLifecycleListener _lifecycle;
  final _running = <_Request>{};
  final _errors = <_Request, String>{};
  AssistantState? _state;
  SpeechStatus? _speech;
  AssistantPreferences? _preferences;
  bool? _bubbleStays;
  List<SpeechVoice>? _voices;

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
    Future<String?> Function() action, {
    required String failure,
  }) async {
    if (!_running.add(request)) return;
    setState(() => _errors.remove(request));
    String? error;
    try {
      error = await action();
    } on Exception {
      error = failure;
    }
    if (!mounted) return;
    setState(() {
      _running.remove(request);
      if (error case final error?) _errors[request] = error;
    });
  }

  void _refresh() {
    unawaited(
      _run(_Request.loadState, () async {
        _state = await widget.ports.platform.state();
        return null;
      }, failure: 'Couldn’t check Android’s settings. Try again.'),
    );
    unawaited(
      _run(_Request.loadSpeech, () async {
        _speech = await widget.ports.speech.status();
        return null;
      }, failure: 'Couldn’t check speech on this phone. Try again.'),
    );
    unawaited(_loadVoices());
    if (_preferences != null) return;
    unawaited(
      _run(_Request.loadPreferences, () async {
        _bubbleStays = await widget.ports.bubble.isAlwaysShown();
        _preferences = await widget.ports.preferences.load();
        return null;
      }, failure: 'Couldn’t load this setting. Try again.'),
    );
  }

  Future<void> _loadVoices() => _run(_Request.loadVoices, () async {
    _voices = await widget.ports.output.voices();
    return null;
  }, failure: 'Couldn’t check the voices on this phone. Try again.');

  Future<void> _openVoices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AssistantVoiceScreen(
          output: widget.ports.output,
          voices: _voices!,
          selected: _preferences!.voice,
          onSelected: _saveVoice,
        ),
      ),
    );
    if (mounted) await _loadVoices();
  }

  Future<void> _saveVoice(String? voice) {
    final (:screenAccess, :sendWhenQuiet, :readAloud, voice: _) = _preferences!;
    return _save((
      screenAccess: screenAccess,
      sendWhenQuiet: sendWhenQuiet,
      readAloud: readAloud,
      voice: voice,
    ));
  }

  Future<void> _turnOnScreen() {
    final (screenAccess: _, :sendWhenQuiet, :readAloud, :voice) = _preferences!;
    return _save((
      screenAccess: true,
      sendWhenQuiet: sendWhenQuiet,
      readAloud: readAloud,
      voice: voice,
    ));
  }

  Future<void> _save(AssistantPreferences next) async {
    await widget.ports.preferences.save(next);
    if (mounted) setState(() => _preferences = next);
  }

  Future<void> _openSettings() => _run(
    _Request.openSettings,
    () async {
      _state = await widget.ports.platform.openAssistantSettings();
      return null;
    },
    failure:
        'Couldn’t open Android’s settings. Open them yourself and look for '
        'the default assistant app.',
  );

  Future<void> _allowScreen() => _run(_Request.allowScreen, () async {
    final state = _state = await widget.ports.platform.requestScreenAccess();
    return state.screenAccess
        ? null
        : 'Android didn’t allow this, so Hermes can’t see your screen.';
  }, failure: 'Couldn’t ask Android for screen access. Try again.');

  Future<void> _allowMicrophone() => _run(_Request.allowMicrophone, () async {
    final platform = widget.ports.platform;
    final permission = await platform.requestMicrophone();
    _state = await platform.state();
    return permission == MicrophonePermission.granted
        ? null
        : 'Android didn’t allow this. You can also turn on the microphone for '
              'Apollo in Android’s settings.';
  }, failure: 'Couldn’t ask Android for the microphone. Try again.');

  Future<void> _download() => _run(_Request.download, () async {
    final speech = _speech = await widget.ports.speech.downloadLanguage();
    return speech.recognition == SpeechRecognition.download
        ? 'The download didn’t finish. Try again.'
        : null;
  }, failure: 'The download didn’t finish. Try again.');

  Future<void> _toggle(
    _Request request,
    AssistantPreferences Function(AssistantPreferences) flip,
  ) => _run(request, () async {
    final next = _preferences = flip(_preferences!);
    try {
      await widget.ports.preferences.save(next);
    } on Exception {
      _preferences = flip(_preferences!);
      rethrow;
    }
    return null;
  }, failure: 'Couldn’t save this setting. Try again.');

  Future<void> _toggleScreen() async {
    await _toggle(
      _Request.saveScreen,
      (saved) => (
        screenAccess: !saved.screenAccess,
        sendWhenQuiet: saved.sendWhenQuiet,
        readAloud: saved.readAloud,
        voice: saved.voice,
      ),
    );
    if (mounted && _screenNeedsAccess && _state!.selected) await _allowScreen();
  }

  Future<void> _toggleSendWhenQuiet() => _toggle(
    _Request.saveSendWhenQuiet,
    (saved) => (
      screenAccess: saved.screenAccess,
      sendWhenQuiet: !saved.sendWhenQuiet,
      readAloud: saved.readAloud,
      voice: saved.voice,
    ),
  );

  Future<void> _toggleReadAloud() => _toggle(
    _Request.saveReadAloud,
    (saved) => (
      screenAccess: saved.screenAccess,
      sendWhenQuiet: saved.sendWhenQuiet,
      readAloud: !saved.readAloud,
      voice: saved.voice,
    ),
  );

  Future<void> _toggleBubble() => _run(_Request.saveBubble, () async {
    final stays = _bubbleStays = !_bubbleStays!;
    try {
      await widget.ports.bubble.setAlwaysShown(shown: stays);
    } on Exception {
      _bubbleStays = !stays;
      rethrow;
    }
    return null;
  }, failure: 'Couldn’t save this setting. Try again.');

  bool get _supported => _state?.supported ?? true;

  bool get _screenNeedsAccess =>
      (_preferences?.screenAccess ?? false) && !(_state?.screenAccess ?? true);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Assistant'),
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
          ApolloGroupedCard(
            rows: [
              _assistantRow(),
              if (_supported) ...[
                if (widget.ports.live case final live?) _liveRow(live),
                _bubbleRow(),
                _screenRow(),
                _speechRow(),
                if (_state case AssistantState(microphone: false))
                  _microphoneRow(),
                _sendWhenQuietRow(),
                _readAloudRow(),
                if (_preferences?.readAloud ?? false) _voiceRow(),
              ],
            ],
          ),
          if (_supported)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
              child: Text(
                'Android doesn’t let apps ask for this role. Apollo opens the '
                'right settings page and you pick it there.',
                textAlign: TextAlign.center,
                style: ApolloTypography.caption(context.apolloColors)
                    .copyWith(color: context.apolloColors.ink2),
              ),
            ),
          if (_preferences case final preferences?
              when _supported && (_state?.selected ?? false))
            PhoneControlSection(
              ports: widget.ports.phoneControl,
              seesScreen: preferences.screenAccess,
              onTurnOnScreen: _turnOnScreen,
            ),
        ],
      ),
    ),
  );

  Widget _assistantRow() {
    final selected = _state?.selected ?? false;
    final loadError = _errors[_Request.loadState];
    return ApolloSettingRow(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Default assistant',
      description: _supported
          ? 'Hold the power button to ask Apollo'
          : 'Needs Android 12 or later.',
      error: loadError ?? (selected ? null : _errors[_Request.openSettings]),
      value: selected ? 'On' : null,
      action: loadError != null
          ? (label: 'Try again', onPressed: _refresh)
          : _state != null && _supported && !selected
          ? (label: 'Open settings', onPressed: _openSettings)
          : null,
    );
  }

  Widget _liveRow(LiveSettingsPorts live) => ApolloSettingRow(
    icon: Icons.graphic_eq_rounded,
    title: 'Live',
    description: 'Talk with Apollo in real time',
    onTap: () => Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LiveSettingsScreen(
          ports: live,
          isDefaultAssistant: _state?.selected ?? false,
        ),
      ),
    ),
    trailing: Icon(
      Icons.chevron_right_rounded,
      color: context.apolloColors.ink2,
    ),
  );

  Widget _bubbleRow() {
    final needsRole = (_bubbleStays ?? false) && !(_state?.selected ?? true);
    return _switchRow(
      icon: Icons.bubble_chart_outlined,
      title: 'Always show the bubble',
      description: needsRole
          ? '$_bubbleRule. Make Apollo the default assistant first.'
          : _bubbleRule,
      error: _errors[_Request.saveBubble],
      value: _bubbleStays,
      onToggle: _toggleBubble,
    );
  }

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
      value: _preferences?.screenAccess,
      onToggle: _toggleScreen,
      action: needsAccess && selected
          ? (
              label: refusal == null ? 'Allow' : 'Try again',
              onPressed: _allowScreen,
            )
          : null,
    );
  }

  Widget _speechRow() {
    final speech = _speech;
    final recognition = speech?.recognition;
    final downloading =
        _running.contains(_Request.download) &&
        recognition == SpeechRecognition.download;
    final loadError = _errors[_Request.loadSpeech];
    final offersDownload = recognition == SpeechRecognition.download;
    return ApolloSettingRow(
      icon: Icons.mic_none_rounded,
      title: speech?.language ?? 'Speech',
      description: switch (recognition) {
        _ when downloading => 'Downloading…',
        SpeechRecognition.unsupported =>
          'Not available on this phone. Apollo sends a voice message instead.',
        _ => 'Lets Apollo hear you without the internet',
      },
      error: downloading
          ? null
          : loadError ?? (offersDownload ? _errors[_Request.download] : null),
      value: recognition == SpeechRecognition.ready ? 'Ready' : null,
      trailing: downloading
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      action: downloading
          ? null
          : loadError != null
          ? (label: 'Try again', onPressed: _refresh)
          : offersDownload
          ? (label: 'Download', onPressed: _download)
          : null,
    );
  }

  Widget _microphoneRow() {
    final error = _errors[_Request.allowMicrophone];
    return ApolloSettingRow(
      icon: Icons.mic_off_outlined,
      title: 'Microphone',
      description: 'Apollo needs it to hear you',
      error: error,
      action: (
        label: error == null ? 'Allow' : 'Try again',
        onPressed: _allowMicrophone,
      ),
    );
  }

  Widget _sendWhenQuietRow() => _switchRow(
    icon: Icons.send_outlined,
    title: 'Send when I stop talking',
    description: 'Otherwise your words wait in the text box',
    error: _errors[_Request.saveSendWhenQuiet],
    value: _preferences?.sendWhenQuiet,
    onToggle: _toggleSendWhenQuiet,
  );

  Widget _readAloudRow() => _switchRow(
    icon: Icons.volume_up_outlined,
    title: 'Read replies aloud',
    description: 'When you asked by voice',
    error: _errors[_Request.saveReadAloud],
    value: _preferences?.readAloud,
    onToggle: _toggleReadAloud,
  );

  Widget _voiceRow() {
    final loadError = _errors[_Request.loadVoices];
    final canChoose = _preferences != null && (_voices?.isNotEmpty ?? false);
    return ApolloSettingRow(
      icon: Icons.record_voice_over_outlined,
      title: 'Voice',
      description: _voiceDescription(),
      error: loadError,
      onTap: canChoose ? _openVoices : null,
      trailing: canChoose
          ? Icon(Icons.chevron_right_rounded, color: context.apolloColors.ink2)
          : null,
      action: loadError == null
          ? null
          : (label: 'Try again', onPressed: _loadVoices),
    );
  }

  String _voiceDescription() {
    final voices = _voices;
    final preferences = _preferences;
    if (voices == null || preferences == null) return 'Checking…';
    if (voices.isEmpty) return 'No offline voices for your phone’s language';
    final chosen = voices
        .where((voice) => voice.id == preferences.voice)
        .firstOrNull;
    if (chosen == null) return automaticVoiceLabel;
    final name = '${voiceLabels(voices)[chosen.id]}, ${chosen.accent}';
    return chosen.isInstalled ? name : '$name. Not downloaded yet.';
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
