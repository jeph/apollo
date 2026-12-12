import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/slash_command_autocomplete.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:material_ui/material_ui.dart';

class ChatDraftScope extends InheritedWidget {
  const new({required this.page, required super.child, super.key});

  final ChatPage page;

  @override
  bool updateShouldNotify(ChatDraftScope oldWidget) => page != oldWidget.page;
}

class ChatComposer extends StatefulWidget {
  const new({
    required this.placeholder,
    required this.onSubmit,
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.slashCommands = const [],
    this.isWorking = false,
    this.isStopping = false,
    this.onStop,
    this.errorText,
    this.autofocus = false,
    super.key,
  });

  final String placeholder;
  final Future<bool> Function(String text) onSubmit;
  final ChatConnectionSnapshot connectionSnapshot;
  final List<SlashCommand> slashCommands;
  final bool isWorking;
  final bool isStopping;
  final Future<void> Function()? onStop;
  final String? errorText;
  final bool autofocus;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  late final ChatPage? _page;
  late final TextEditingController _textController;
  final FocusNode _focusNode = FocusNode();
  String _previousText = '';
  bool _hasNonBlankText = false;
  bool _isSubmitting = false;
  List<SlashCommandSuggestion> _slashSuggestions = const [];

  @override
  void initState() {
    super.initState();
    _page = context.getInheritedWidgetOfExactType<ChatDraftScope>()?.page;
    _textController = TextEditingController(text: _page?.draft);
    _textController.addListener(_handleTextChanged);
    _handleTextChanged();
  }

  @override
  void didUpdateWidget(covariant ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slashCommands != widget.slashCommands ||
        oldWidget.isWorking != widget.isWorking) {
      _slashSuggestions = _suggestions(_textController.text);
    }
  }

  @override
  void dispose() {
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<SlashCommandSuggestion> _suggestions(String text) => widget.isWorking
      ? const []
      : filterSlashCommandSuggestions(widget.slashCommands, text);

  void _handleTextChanged() {
    final nextText = _textController.text;
    if (nextText == _previousText) {
      return;
    }
    final isSlashModeChanged =
        nextText.startsWith('/') != _previousText.startsWith('/');
    _previousText = nextText;
    _page?.draft = nextText;
    final nextHasText = nextText.trimLeft().isNotEmpty;
    final nextSuggestions = _suggestions(nextText);
    if (nextHasText != _hasNonBlankText ||
        !listsEqual(nextSuggestions, _slashSuggestions) ||
        isSlashModeChanged) {
      setState(() {
        _hasNonBlankText = nextHasText;
        _slashSuggestions = nextSuggestions;
      });
    }
  }

  void _applySlashSuggestion(SlashCommandSuggestion suggestion) {
    final text = suggestion.insertText;
    _textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
  }

  bool get _canSend =>
      _hasNonBlankText &&
      !_isSubmitting &&
      !widget.connectionSnapshot.isRelayUnreachable;

  Future<void> _submit() async {
    if (!_canSend) {
      return;
    }
    final text = _textController.text;
    setState(() => _isSubmitting = true);
    try {
      final accepted = await widget.onSubmit(text);
      if (accepted && _page?.draft == text) _page?.draft = '';
      if (accepted && mounted && _textController.text == text) {
        _textController.clear();
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final showSuggestions = _slashSuggestions.isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, showSuggestions ? 0 : 10, 14, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxHeight;
            final inputHeight = height < 52
                ? height
                : (height * 0.55).clamp(52.0, height);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.connectionSnapshot.isUnreachable)
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ChatConnectionBanner(
                        snapshot: widget.connectionSnapshot,
                      ),
                    ),
                  ),
                if (showSuggestions)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SlashCommandAutocomplete(
                        suggestions: _slashSuggestions,
                        onSelect: _applySlashSuggestion,
                      ),
                    ),
                  ),
                if (widget.errorText case final error?)
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        error,
                        style: ApolloTypography.caption(colors)
                            .copyWith(color: colors.alert),
                      ),
                    ),
                  ),
                RepaintBoundary(child: _buildInput(context, inputHeight)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildInput(BuildContext context, double maxHeight) {
    final colors = context.apolloColors;
    final canStop =
        !widget.isStopping && !widget.connectionSnapshot.isUnreachable;
    final isSlashInput = _textController.text.startsWith('/');
    final inputStyle = isSlashInput
        ? ApolloTypography.mono(colors)
              .copyWith(fontSize: 15, height: 22 / 15, color: colors.ink)
        : ApolloTypography.message(colors);

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(28),
      ),
      padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: TextField(
                key: const ValueKey<String>('chat-composer-input'),
                controller: _textController,
                focusNode: _focusNode,
                autofocus: widget.autofocus,
                textAlignVertical: TextAlignVertical.center,
                minLines: 1,
                maxLines: 5,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: inputStyle,
                cursorColor: colors.accent,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.only(top: 5, bottom: 7),
                  hintText: widget.placeholder,
                  hintStyle: ApolloTypography.message(colors)
                      .copyWith(color: colors.ink3),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (widget.isWorking && widget.onStop != null)
            _StopButton(
              enabled: canStop,
              onPressed: canStop ? () => unawaited(widget.onStop!()) : null,
            )
          else
            _SendButton(
              enabled: _canSend,
              onPressed: _canSend ? () => unawaited(_submit()) : null,
            ),
        ],
      ),
    );
  }
}

class _StopButton extends StatelessWidget {
  const new({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final background = enabled ? colors.bubble : colors.line2;
    final foreground = enabled ? colors.bubbleInk : colors.ink3;

    return Tooltip(
      message: 'Stop response',
      child: Semantics(
        button: true,
        enabled: enabled,
        label: 'Stop response',
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: background,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: foreground,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const SizedBox(width: 12, height: 12),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const new({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final background = enabled ? colors.accent : colors.line2;
    final foreground = enabled ? colors.accentInk : colors.ink3;

    return Tooltip(
      message: 'Send message',
      child: Semantics(
        button: true,
        enabled: enabled,
        label: 'Send message',
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: background,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: Center(
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 20,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
