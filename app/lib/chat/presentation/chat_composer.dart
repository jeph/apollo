import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/attachments/attachment_button.dart';
import 'package:apollo/chat/presentation/attachments/attachment_card.dart';
import 'package:apollo/chat/presentation/attachments/attachment_drop_target.dart';
import 'package:apollo/chat/presentation/attachments/attachment_scope.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/shared_content_destination_selector.dart';
import 'package:apollo/chat/presentation/slash_command_autocomplete.dart';
import 'package:apollo/chat/presentation/voice_button.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

class ChatDraftScope extends InheritedWidget {
  const new({
    required this.page,
    required super.child,
    this.composerFocus,
    this.allowScreenshot = false,
    super.key,
  });

  final ChatPage page;
  final FocusNode? composerFocus;
  final bool allowScreenshot;

  @override
  bool updateShouldNotify(ChatDraftScope oldWidget) =>
      page != oldWidget.page || allowScreenshot != oldWidget.allowScreenshot;
}

typedef SubmitChatMessage = Future<bool> Function(
  String text, {
  required List<OutgoingAttachment> attachments,
});

typedef TakeQueuedMessage = Future<List<OutgoingAttachment>?> Function(
  PendingChatMessage message,
);

class ChatComposer extends StatefulWidget {
  const new({
    required this.onSubmit,
    this.placeholder = 'Ask anything',
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.slashCommands = const [],
    this.isWorking = false,
    this.isStopping = false,
    this.onStop,
    this.pendingMessages = const [],
    this.onTakeQueuedMessage,
    this.errorText,
    this.padding = const EdgeInsets.fromLTRB(14, 10, 14, 14),
    this.talk,
    this.live,
    this.share,
    this.onEdited,
    super.key,
  });

  final String placeholder;
  final SubmitChatMessage onSubmit;
  final ChatConnectionSnapshot connectionSnapshot;
  final List<SlashCommand> slashCommands;
  final bool isWorking;
  final bool isStopping;
  final Future<void> Function()? onStop;
  final List<PendingChatMessage> pendingMessages;
  final TakeQueuedMessage? onTakeQueuedMessage;
  final String? errorText;

  final EdgeInsets padding;

  /// Offers dictation in place of recorded voice messages. A non-null `onSend`
  /// takes the place of [onSubmit] while there may be more words to come.
  /// `soundLevel` goes from 0 to 1 and is null while the microphone is off.
  final ({
    String label,
    bool active,
    ValueListenable<double?> soundLevel,
    VoidCallback onPressed,
    Future<void> Function()? onSend,
  })?
  talk;

  /// Takes the place of voice messages and [talk], until there is something to
  /// send.
  final Widget? live;

  /// Beside [live] while there is nothing to send or to stop.
  final Widget? share;

  /// Called when the user, and not [ChatPage.fillDraft], changes the text.
  final ValueChanged<String>? onEdited;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  /// Keeps the text field, and with it the keyboard, when it changes places.
  final GlobalKey _fieldKey = GlobalKey();
  late final ChatPage _page;
  ShareDraft? _share;
  late final TextEditingController _textController;
  late final FocusNode _focusNode;
  FocusNode? _localFocus;
  bool _sendsFromKeyboardApp = false;
  String _previousText = '';
  bool _hasNonBlankText = false;
  bool _picking = false;
  String? _localError;
  List<OutgoingAttachment> _attachments = const [];

  String? _editingId;
  ValueNotifier<String?> get _submittingText => _page.submittingText;
  bool get _editing => _editingId != null || _page.editingQueued;
  bool get _busy => _submittingText.value != null || _picking || _editing;
  bool get _canAttach =>
      !_busy &&
      _attachments.length < maxAttachmentCount &&
      remainingAttachmentBytes(_attachments) > 0;
  bool get _canEdit =>
      !_busy &&
      !widget.isStopping &&
      widget.connectionSnapshot.isConnected &&
      widget.onTakeQueuedMessage != null &&
      _textController.text.isEmpty &&
      !_hasDraft;
  bool get _hasDraft =>
      _hasNonBlankText || _attachments.isNotEmpty || _share?.text != null;
  bool get _canSend =>
      !_busy &&
      !widget.isStopping &&
      !widget.connectionSnapshot.isRelayUnreachable &&
      _hasDraft;
  List<SlashCommandSuggestion> _slashSuggestions = const [];

  @override
  void initState() {
    super.initState();
    final scope = context.getInheritedWidgetOfExactType<ChatDraftScope>()!;
    _page = scope.page;
    _share = _page.share;
    _submittingText.addListener(_submissionChanged);
    _page.draftFills.addListener(_draftFilled);
    _focusNode = scope.composerFocus ?? (_localFocus = FocusNode());
    _attachments = _page.draftAttachments;
    _textController = TextEditingController(text: _page.draft);
    _textController.addListener(_handleTextChanged);
    _handleTextChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final attached = PhysicalKeyboardScope.isConnected(context);
    if (attached == _sendsFromKeyboardApp) return;
    _sendsFromKeyboardApp = attached;
    if (!_focusNode.hasFocus) return;
    // A focused field keeps the Enter action that it opened with.
    _focusNode.unfocus();
    scheduleMicrotask(() {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page.share != _share) {
      _share = _page.share;
      _attachments = _page.draftAttachments;
      if (_textController.text != _page.draft) {
        _textController.text = _page.draft;
      }
      _localError = null;
    }
    if (!_editing && !_hasDraft && _textController.text.isEmpty) {
      _restorePageDraft();
    }
    if (oldWidget.slashCommands != widget.slashCommands ||
        oldWidget.isWorking != widget.isWorking) {
      _slashSuggestions = _suggestions(_textController.text);
    }
  }

  @override
  void dispose() {
    _submittingText.removeListener(_submissionChanged);
    _page.draftFills.removeListener(_draftFilled);
    _textController
      ..removeListener(_handleTextChanged)
      ..dispose();
    _localFocus?.dispose();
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
    final pending = _submittingText.value;
    if (pending != null &&
        _previousText.isEmpty &&
        pending.isNotEmpty &&
        nextText.trim() == pending.trim()) {
      _textController.clear();
      return;
    }
    final fromUser = nextText != _page.draft && pending == null;
    final modeChanged =
        nextText.isEmpty != _previousText.isEmpty ||
        nextText.startsWith('/') != _previousText.startsWith('/');
    _previousText = nextText;
    _page.draft = nextText;
    final nextHasText = nextText.trimLeft().isNotEmpty;
    final nextSuggestions = _suggestions(nextText);
    if (nextHasText != _hasNonBlankText ||
        !listsEqual(nextSuggestions, _slashSuggestions) ||
        modeChanged) {
      setState(() {
        _hasNonBlankText = nextHasText;
        _slashSuggestions = nextSuggestions;
      });
    }
    if (fromUser) widget.onEdited?.call(nextText);
  }

  void _draftFilled() {
    if (_submittingText.value != null) return;
    if (_textController.text != _page.draft) {
      _textController.value = TextEditingValue(
        text: _page.draft,
        selection: TextSelection.collapsed(offset: _page.draft.length),
      );
    }
    setState(() => _attachments = _page.draftAttachments);
  }

  Future<void> _editQueued(PendingChatMessage message) async {
    if (!_canEdit) return;
    setState(() {
      _editingId = message.clientMessageId;
      _localError = null;
    });
    try {
      final files = await widget.onTakeQueuedMessage!(message);
      if (!mounted || files == null) return;
      _attachments = files;
      _page.draftAttachments = files;
      _fillDraft(message.text);
    } finally {
      if (mounted) setState(() => _editingId = null);
    }
  }

  void _fillDraft(String text) {
    _textController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
  }

  void _pick(AttachmentSource source) {
    final files = AttachmentScope.of(context).files;
    unawaited(_attach((existing) => files.pick(source, existing)));
  }

  void _attachFromKeyboard(KeyboardInsertedContent content) {
    unawaited(
      _attach((existing) async {
        final bytes = content.data;
        if (bytes == null || bytes.isEmpty) {
          throw const AttachmentSelectionException(
            'Couldn’t get this image from the keyboard. Try again.',
          );
        }
        final extension = extensionFromMime(content.mimeType);
        return await readAttachments(
          [
            (
              name: ['image', ?extension].join('.'),
              length: () async => bytes.length,
              readAsBytes: () async => bytes,
            ),
          ],
          existing,
          source: AttachmentSource.photos,
        );
      }),
    );
  }

  Future<void> _attach(AttachmentLoader load) async {
    if (!_canAttach) return;
    setState(() {
      _localError = null;
      _picking = true;
    });
    try {
      final picked = await load(_attachments);
      if (mounted && picked.isNotEmpty) {
        _attachments = [..._attachments, ...picked];
        _page.draftAttachments = _attachments;
      }
    } on AttachmentSelectionException catch (error) {
      _localError = error.message;
    } on Exception {
      _localError =
          'Couldn’t open the selection. Check file access and try again.';
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        if (isDesktop) _focusNode.requestFocus();
      }
    }
  }

  void _remove(int index) {
    if (_busy) return;
    setState(() {
      _share?.files.remove(_attachments[index]);
      _clearEmptyShare();
      _attachments = [..._attachments]..removeAt(index);
      _page.draftAttachments = _attachments;
      _localError = null;
    });
  }

  void _clearEmptyShare() {
    if (_share?.text == null && (_share?.files.isEmpty ?? false)) {
      _page.share = null;
      _share = null;
    }
  }

  void _removeText() {
    setState(() {
      _share?.text = null;
      _clearEmptyShare();
      _localError = null;
    });
  }

  void _sendRecording(OutgoingAttachment clip) {
    if (_busy || _hasDraft) return;
    setState(() {
      _attachments = [clip];
      _page.draftAttachments = _attachments;
    });
    unawaited(_submit());
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!_focusNode.hasPrimaryFocus ||
        !_focusNode.canRequestFocus ||
        event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final value = _textController.value;
    if (isComposing(value)) return KeyEventResult.skipRemainingHandlers;
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _attachments.isEmpty &&
        _slashSuggestions.isNotEmpty) {
      setState(() => _slashSuggestions = const []);
      return KeyEventResult.handled;
    }
    if (!isHardwareEnter(event)) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isControlPressed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent || _editing) {
      return KeyEventResult.handled;
    }
    if (keyboard.isShiftPressed) {
      final selection = value.selection;
      if (!selection.isValid) return KeyEventResult.ignored;
      _textController.value = TextEditingValue(
        text: value.text.replaceRange(selection.start, selection.end, '\n'),
        selection: TextSelection.collapsed(offset: selection.start + 1),
      );
    } else {
      unawaited(_submit());
    }
    return KeyEventResult.handled;
  }

  void _restorePageDraft() {
    _attachments = _page.draftAttachments;
    if (_textController.text.isEmpty && _page.draft.isNotEmpty) {
      _fillDraft(_page.draft);
    }
  }

  void _submissionChanged() {
    if (_submittingText.value == null) _restorePageDraft();
    setState(() {});
  }

  Future<void> _submit() async {
    if (!_canSend) return;
    if (widget.talk?.onSend case final send?) return await send();
    final value = _textController.value;
    final files = _attachments;
    final share = _share;
    _page.share = null;
    _share = null;
    _localError = null;
    _submittingText.value = value.text;
    _textController.clear();
    _attachments = const [];
    _page.draftAttachments = const [];
    var accepted = false;
    try {
      accepted = await widget.onSubmit(
        share?.message(value.text) ?? value.text,
        attachments: files,
      );
    } on Exception {
      _localError = 'Couldn’t queue this message. Check storage and try again.';
    } finally {
      if (!accepted) {
        _page.share = share;
        _share = share;
        _attachments = files;
        _page.draftAttachments = files;
        if (!mounted && _page.draft == '') _page.draft = value.text;
      }
      _submittingText.value = null;
      if (!accepted && mounted && _textController.text.isEmpty) {
        _textController.value = value.copyWith(composing: TextRange.empty);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final showSuggestions =
        _share == null && _attachments.isEmpty && _slashSuggestions.isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: showSuggestions
            ? widget.padding.copyWith(top: 0)
            : widget.padding,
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
                if (showSuggestions)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SlashCommandAutocomplete(
                        suggestions: _slashSuggestions,
                        onSelect: (suggestion) =>
                            _fillDraft(suggestion.insertText),
                      ),
                    ),
                  ),
                if (_localError ?? widget.errorText case final error?)
                  Flexible(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: ApolloTypography.caption(colors)
                              .copyWith(color: colors.alert),
                        ),
                      ),
                    ),
                  ),
                if (_share != null || _attachments.isNotEmpty)
                  Flexible(
                    flex: 3,
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_share case final share?)
                            ShareDestinationButton(
                              share: share,
                              enabled: !_busy,
                              onError: (message) =>
                                  setState(() => _localError = message),
                            ),
                          if (_share?.text case final selection?)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: SharedTextCard(
                                text: selection,
                                onRemove: _busy ? null : _removeText,
                              ),
                            ),
                          if (_attachments.isNotEmpty)
                            _AttachmentTray(
                              width: constraints.maxWidth,
                              files: _attachments,
                              onRemove: _remove,
                            ),
                        ],
                      ),
                    ),
                  ),
                if (widget.pendingMessages.isNotEmpty)
                  Flexible(
                    child: _PendingMessages(
                      messages: widget.pendingMessages,
                      editingId: _editingId,
                      onEdit: _canEdit ? _editQueued : null,
                    ),
                  ),
                RepaintBoundary(
                  child: _buildInput(
                    context,
                    maxWidth: constraints.maxWidth,
                    maxHeight: inputHeight,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _attachmentControl(BuildContext context) => SizedBox.square(
    dimension: 40,
    child: _picking
        ? const Padding(
            padding: EdgeInsets.all(10),
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : AttachmentButton(
            enabled: _canAttach,
            allowScreenshot: context
                .dependOnInheritedWidgetOfExactType<ChatDraftScope>()!
                .allowScreenshot,
            onSelected: _pick,
          ),
  );

  Widget? get _send => _hasDraft || widget.talk?.onSend != null
      ? _SendButton(
          enabled: _canSend,
          onPressed: _canSend ? () => unawaited(_submit()) : null,
        )
      : null;

  Widget? _stop(bool canStop) {
    if (!widget.isWorking || widget.onStop == null) return null;
    return _StopButton(
      enabled: canStop,
      onPressed: canStop ? () => unawaited(widget.onStop!()) : null,
    );
  }

  /// At a large font, words that no longer fit beside the buttons get a line of
  /// their own. What is typed doesn't matter, or the field would jump.
  bool _needsOwnLine(BuildContext context, double maxWidth) {
    if (widget.live == null) return false;
    final words = TextPainter(
      text: TextSpan(
        text: widget.placeholder,
        style: ApolloTypography.message(context.apolloColors),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = words.width;
    words.dispose();
    final hasTwoButtons = widget.share != null || widget.isWorking;
    final buttons = 40 + (hasTwoButtons ? _ActionSlotState._width : 0);
    return width > maxWidth - 2 * 6 - 40 - 6 - 10 - buttons;
  }

  Widget _buildInput(
    BuildContext context, {
    required double maxWidth,
    required double maxHeight,
  }) {
    final colors = context.apolloColors;
    final canStop =
        !_busy &&
        !widget.isStopping &&
        !widget.connectionSnapshot.isUnreachable;
    final isSlashInput = _textController.text.startsWith('/');
    final inputStyle = isSlashInput
        ? ApolloTypography.mono(colors)
              .copyWith(fontSize: 15, height: 22 / 15, color: colors.ink)
        : ApolloTypography.message(colors);

    final field = ConstrainedBox(
      key: _fieldKey,
      constraints: const BoxConstraints(minHeight: 40),
      child: Center(
        heightFactor: 1,
        child: TextField(
          key: const ValueKey<String>('chat-composer-input'),
          controller: _textController,
          readOnly: _editing,
          focusNode: _focusNode,
          autofocus: isDesktop,
          selectAllOnFocus: isDesktop ? false : null,
          textAlignVertical: TextAlignVertical.center,
          minLines: 1,
          maxLines: 5,
          keyboardType: TextInputType.multiline,
          textInputAction: _sendsFromKeyboardApp ? TextInputAction.send : null,
          onEditingComplete: _sendsFromKeyboardApp
              ? _textController.clearComposing
              : null,
          onSubmitted: _sendsFromKeyboardApp
              ? (_) => unawaited(_submit())
              : null,
          textCapitalization: TextCapitalization.sentences,
          contentInsertionConfiguration: ContentInsertionConfiguration(
            onContentInserted: _attachFromKeyboard,
          ),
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
            visualDensity: VisualDensity.standard,
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            hintText: _share != null
                ? 'Ask about this'
                : _attachments.isEmpty
                ? widget.placeholder
                : 'Add a caption',
            hintStyle: ApolloTypography.message(colors)
                .copyWith(color: colors.ink3),
          ),
        ),
      ),
    );
    final hasOwnLine = _needsOwnLine(context, maxWidth);
    final buttons = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _attachmentControl(context),
        const SizedBox(width: 6),
        if (hasOwnLine) const Spacer() else Expanded(child: field),
        const SizedBox(width: 10),
        if (widget.live case final live?) ...[
          _ActionSlot(
            alignment: AlignmentDirectional.centerStart,
            child: _send == null ? _stop(canStop) ?? widget.share : null,
          ),
          _send ?? live,
        ] else if (widget.talk case final talk?) ...[
          _TalkButton(
            label: talk.label,
            active: talk.active,
            soundLevel: talk.soundLevel,
            onPressed: talk.onPressed,
          ),
          _ActionSlot(child: _send ?? _stop(canStop)),
        ] else if (_send ?? _stop(canStop) case final action?)
          action
        else
          VoiceButton(
            enabled: !_busy && !widget.connectionSnapshot.isRelayUnreachable,
            recorder: () => AttachmentScope.of(context).recorder,
            onRecorded: _sendRecording,
            onError: (message) => setState(() => _localError = message),
          ),
      ],
    );
    final input = hasOwnLine
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: field,
                ),
              ),
              buttons,
            ],
          )
        : buttons;

    Widget box(Widget child, {bool focused = false}) => Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(28),
        border: focused ? Border.all(color: colors.accent) : null,
      ),
      padding: EdgeInsets.all(focused ? 5 : 6),
      child: child,
    );

    return Focus(
      canRequestFocus: false,
      onKeyEvent: _handleKey,
      child: !isDesktop
          ? box(input)
          : AttachmentDropTarget(
              canDrop: () => _canAttach && _focusNode.canRequestFocus,
              onDrop: _attach,
              child: ListenableBuilder(
                listenable: _focusNode,
                builder: (context, child) =>
                    box(child!, focused: _focusNode.hasFocus),
                child: input,
              ),
            ),
    );
  }
}

class _TalkButton extends StatelessWidget {
  const new({
    required this.label,
    required this.active,
    required this.soundLevel,
    required this.onPressed,
  });

  static const _halo = 6.0;

  final String label;
  final bool active;
  final ValueListenable<double?> soundLevel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final still = MediaQuery.disableAnimationsOf(context);
    return ValueListenableBuilder(
      valueListenable: soundLevel,
      builder: (_, level, child) => AnimatedContainer(
        duration: still ? Duration.zero : const Duration(milliseconds: 120),
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: colors.accent.withValues(alpha: active ? 0.3 : 0),
              spreadRadius: active ? _halo * (level ?? 0) : 0,
            ),
          ],
        ),
        child: child,
      ),
      child: IconButton(
        tooltip: label,
        isSelected: active,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          foregroundColor: active ? colors.accentInk : colors.accent,
          backgroundColor: active ? colors.accent : Colors.transparent,
        ),
        selectedIcon: const Icon(Icons.mic_rounded, size: 24),
        icon: const Icon(Icons.mic_none_rounded, size: 24),
      ),
    );
  }
}

/// Makes room for a button softly, so that its neighbour glides aside.
class _ActionSlot extends StatefulWidget {
  const new({
    required this.child,
    this.alignment = AlignmentDirectional.centerEnd,
  });

  final Widget? child;

  /// Where the button leaves its gap to a neighbour.
  final AlignmentDirectional alignment;

  @override
  State<_ActionSlot> createState() => _ActionSlotState();
}

class _ActionSlotState extends State<_ActionSlot> {
  static const _width = 46.0;
  static const _buttonWidth = 40.0;

  Widget? _last;

  @override
  Widget build(BuildContext context) {
    final child = _last = widget.child ?? _last;
    final shown = widget.child != null;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (_, size, child) => SizedBox(
        width: _width * size,
        height: _buttonWidth,
        child: size == 0
            ? null
            : OverflowBox(
                alignment: widget.alignment,
                minWidth: _buttonWidth,
                maxWidth: _buttonWidth,
                child: Transform.scale(scale: size, child: child),
              ),
      ),
      child: IgnorePointer(
        ignoring: !shown,
        child: ExcludeSemantics(excluding: !shown, child: child),
      ),
    );
  }
}

class _PendingMessages extends StatelessWidget {
  const new({
    required this.messages,
    required this.editingId,
    required this.onEdit,
  });

  final List<PendingChatMessage> messages;
  final String? editingId;
  final Future<void> Function(PendingChatMessage)? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final steers = <PendingChatMessage>[];
    final queued = <PendingChatMessage>[];
    for (final message in messages) {
      (message.isQueued ? queued : steers).add(message);
    }
    final queuedStart = steers.isEmpty ? 0 : 1;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: const BoxConstraints(maxHeight: 144),
      decoration: BoxDecoration(
        color: colors.wash,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.line2),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.separated(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: queued.length + queuedStart,
        separatorBuilder: (_, _) =>
            Divider(height: 1, indent: 14, endIndent: 14, color: colors.line2),
        itemBuilder: (context, index) => index < queuedStart
            ? _SteeringGroup(messages: steers)
            : _QueuedRow(
                message: queued[index - queuedStart],
                editingId: editingId,
                onEdit: onEdit,
              ),
      ),
    );
  }
}

class _SteeringGroup extends StatelessWidget {
  const new({required this.messages});

  final List<PendingChatMessage> messages;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            'Steering',
            style: ApolloTypography.sectionLabel(colors)
                .copyWith(color: colors.accent),
          ),
          for (final steer in messages) _PendingPreview(message: steer),
        ],
      ),
    );
  }
}

class _QueuedRow extends StatelessWidget {
  const new({
    required this.message,
    required this.editingId,
    required this.onEdit,
  });

  final PendingChatMessage message;
  final String? editingId;
  final Future<void> Function(PendingChatMessage)? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final edit = onEdit;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          spacing: 8,
          children: [
            Icon(Icons.schedule_rounded, size: 16, color: colors.ink2),
            Text(
              'Queued',
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(color: colors.ink2),
            ),
            if (message.attachments.isNotEmpty)
              Icon(Icons.attach_file_rounded, size: 15, color: colors.ink2),
            Expanded(child: _PendingPreview(message: message)),
            _EditQueuedButton(
              editing: editingId == message.clientMessageId,
              onPressed: edit == null ? null : () => unawaited(edit(message)),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingPreview extends StatelessWidget {
  const new({required this.message});

  final PendingChatMessage message;

  static final _whitespace = RegExp(r'\s+');

  String get _preview {
    final text = message.text;
    const limit = 160;
    final truncated = text.length > limit;
    final prefix = truncated
        ? text.substring(0, limit).characters.skipLast(1).toString()
        : text;
    final line = prefix.replaceAll(_whitespace, ' ').trim();
    if (truncated) return '$line…';
    if (line.isNotEmpty || message.attachments.isEmpty) return line;
    return message.attachments.first.name;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Text(
      _preview,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ApolloTypography.caption(colors).copyWith(color: colors.ink),
    );
  }
}

class _EditQueuedButton extends StatelessWidget {
  const new({required this.editing, required this.onPressed});

  final bool editing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return IconButton.filled(
      tooltip: 'Edit queued message',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: colors.accent,
        foregroundColor: colors.accentInk,
        disabledBackgroundColor: colors.line2,
        disabledForegroundColor: colors.ink3,
        minimumSize: const Size.square(32),
        padding: const EdgeInsets.all(6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      icon: editing
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.edit_rounded, size: 20),
    );
  }
}

class _AttachmentTray extends StatelessWidget {
  const new({required this.width, required this.files, required this.onRemove});

  final double width;
  final List<OutgoingAttachment> files;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final cardConstraints = BoxConstraints(
      maxWidth: files.length > 1 ? width * 0.75 : width,
    );
    return SingleChildScrollView(
      primary: false,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        spacing: 8,
        children: [
          for (var i = 0; i < files.length; i++)
            ConstrainedBox(
              constraints: cardConstraints,
              child: AttachmentCard.local(
                files[i],
                onRemove: () => onRemove(i),
              ),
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
            child: ApolloInkWell(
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
            child: ApolloInkWell(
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
