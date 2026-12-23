import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/voice_labels.dart';
import 'package:material_ui/material_ui.dart';

const _sample = 'Hi, I’m Apollo. This is how I’ll read your replies.';

class AssistantVoiceScreen extends StatefulWidget {
  const new({
    required this.output,
    required this.voices,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final SpeechOutput output;
  final List<SpeechVoice> voices;
  final String? selected;
  final Future<void> Function(String? voice) onSelected;

  @override
  State<AssistantVoiceScreen> createState() => _AssistantVoiceScreenState();
}

class _AssistantVoiceScreenState extends State<AssistantVoiceScreen> {
  late final AppLifecycleListener _lifecycle;
  late List<SpeechVoice> _voices = widget.voices;
  late String? _selected = _find(widget.selected)?.id;
  final _downloading = <String>{};
  StreamSubscription<SpeakEvent>? _sampling;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _stopSample);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_sampling?.cancel());
    super.dispose();
  }

  SpeechVoice? _find(String? id) =>
      _voices.where((voice) => voice.id == id).firstOrNull;

  bool get _isHidden => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden || AppLifecycleState.paused => true,
    _ => false,
  };

  bool _isWaitingFor(String? id) => mounted && _selected == id;

  Future<void> _choose(String? id) async {
    final previous = _selected;
    _stopSample();
    setState(() {
      _selected = id;
      _error = null;
    });
    try {
      await widget.onSelected(id);
    } on Exception {
      if (!_isWaitingFor(id)) return;
      setState(() {
        _selected = previous;
        _error = 'Couldn’t save this voice. Try again.';
      });
      return;
    }
    if (id != null && !await _download(id)) return;
    if (_isWaitingFor(id)) _playSample(id);
  }

  Future<bool> _download(String id) async {
    if (_find(id)?.isInstalled ?? true) return true;
    if (!mounted || !_downloading.add(id)) return false;
    setState(() {});
    final voices = await _voicesAfterDownload(id);
    _downloading.remove(id);
    if (!mounted) return false;
    _voices = voices;
    final isInstalled = _find(id)?.isInstalled ?? false;
    setState(() {
      if (isInstalled || _selected != id) return;
      _error =
          'Not downloaded yet. Check your connection, then tap to try again.';
    });
    return isInstalled;
  }

  Future<List<SpeechVoice>> _voicesAfterDownload(String id) async {
    try {
      return await widget.output.downloadVoice(id);
    } on SpeechFailure {
      return _voices;
    }
  }

  void _playSample(String? id) {
    if (_isHidden) return;
    _stopSample();
    setState(() {
      _sampling = widget.output
          .speak(_sample, voice: id)
          .listen(_onSampleEvent, onDone: _stopSample);
    });
  }

  void _onSampleEvent(SpeakEvent event) {
    if (event is! SpeechFailed) return;
    setState(() => _error = 'Couldn’t play this voice. Tap to try again.');
  }

  void _stopSample() {
    unawaited(_sampling?.cancel());
    if (mounted) setState(() => _sampling = null);
  }

  @override
  Widget build(BuildContext context) {
    final labels = voiceLabels(_voices);
    final accents = <String, List<SpeechVoice>>{};
    for (final voice in _voices) {
      accents.putIfAbsent(voice.accent, () => []).add(voice);
    }
    return Scaffold(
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
            ApolloGroupedCard(
              rows: [
                _row(
                  id: null,
                  label: automaticVoiceLabel,
                  description: 'Your phone picks the voice',
                ),
              ],
            ),
            for (final MapEntry(key: accent, value: voices)
                in accents.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
                child: Semantics(
                  header: true,
                  child: Text(
                    accent,
                    style: ApolloTypography.sectionLabel(context.apolloColors)
                        .copyWith(color: context.apolloColors.ink2),
                  ),
                ),
              ),
              ApolloGroupedCard(
                rows: [
                  for (final SpeechVoice(:id, :isInstalled) in voices)
                    _row(
                      id: id,
                      label: labels[id]!,
                      description: isInstalled
                          ? null
                          : id == _selected
                          ? 'Not downloaded. Tap to download it.'
                          : 'Downloads when you choose it',
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row({
    required String? id,
    required String label,
    required String? description,
  }) {
    final isSelected = _selected == id;
    final isDownloading = _downloading.contains(id);
    return _VoiceRow(
      label: label,
      description: isDownloading ? 'Downloading…' : description,
      error: isSelected ? _error : null,
      isSelected: isSelected,
      isDownloading: isDownloading,
      isPlaying: isSelected && _sampling != null,
      onTap: () => _choose(id),
    );
  }
}

class _VoiceRow extends StatelessWidget {
  const new({
    required this.label,
    required this.description,
    required this.error,
    required this.isSelected,
    required this.isDownloading,
    required this.isPlaying,
    required this.onTap,
  });

  final String label;
  final String? description;
  final String? error;
  final bool isSelected;
  final bool isDownloading;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: ApolloInkWell(
          onTap: onTap,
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
                        Text(label, style: ApolloTypography.body(colors)),
                        if (error ?? description case final caption?)
                          Semantics(
                            liveRegion: isSelected,
                            child: Text(
                              caption,
                              style: ApolloTypography.caption(colors).copyWith(
                                color: error == null
                                    ? colors.ink2
                                    : colors.alert,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isDownloading)
                    const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  if (isPlaying)
                    Icon(
                      Icons.volume_up_rounded,
                      size: 20,
                      color: colors.accent,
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
