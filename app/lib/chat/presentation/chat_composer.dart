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
import 'package:apollo/chat/presentation/chat_controls.dart';
import 'package:apollo/chat/presentation/shared_content_destination_selector.dart';
import 'package:apollo/chat/presentation/slash_command_autocomplete.dart';
import 'package:apollo/chat/presentation/voice_button.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/free_parts.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:apollo/shared/text_field_semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';

class const ChatDraftScope({
  required final ChatPage page,
  required super.child,
  final FocusNode? composerFocus,
  final bool allowScreenshot = false,
  super.key,
}) extends InheritedWidget {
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

class const ChatComposer({
  required final SubmitChatMessage onSubmit,
  final String placeholder = 'Ask anything',
  final ChatConnectionSnapshot connectionSnapshot =
      const ChatConnectionSnapshot.connected(),
  final List<SlashCommand> slashCommands = const [],
  final bool isWorking = false,
  final bool isStopping = false,
  final Future<void> Function()? onStop,
  final List<PendingChatMessage> pendingMessages = const [],
  final List<OutboxMessage> sendingMessages = const [],
  final TakeQueuedMessage? onTakeQueuedMessage,
  final String? errorText,
  final EdgeInsets padding = const EdgeInsets.fromLTRB(14, 10, 14, 14),
  final bool offersVoiceMessages = true,
  final VoidCallback? onTyped,
  super.key,
}) extends StatefulWidget {
  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState() extends State<ChatComposer> {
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
    final modeChanged =
        nextText.isEmpty != _previousText.isEmpty ||
        nextText.startsWith('/') != _previousText.startsWith('/');
    _previousText = nextText;
    if (_page.draft != nextText) widget.onTyped?.call();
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

  Future<void> _paste(VoidCallback pasteText) async {
    final files = AttachmentScope.of(context).files;
    var isText = true;
    await _attach((existing) async {
      isText = false;
      final pasted = await files.paste(existing);
      isText = pasted == null;
      return pasted ?? const [];
    });
    if (isText && mounted) pasteText();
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
                if (widget.pendingMessages.isNotEmpty ||
                    widget.sendingMessages.isNotEmpty)
                  Flexible(
                    child: _PendingMessages(
                      messages: widget.pendingMessages,
                      sending: widget.sendingMessages,
                      editingId: _editingId,
                      onEdit: _canEdit ? _editQueued : null,
                    ),
                  ),
                FreePart(
                  child: RepaintBoundary(
                    child: _buildInput(context, maxHeight: inputHeight),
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

  Widget? _send(ApolloColors colors) => _hasDraft
      ? FilledCircleButton(
          key: const ValueKey<String>('send-message'),
          label: 'Send message',
          background: colors.accent,
          foreground: colors.accentInk,
          onPressed: _canSend ? () => unawaited(_submit()) : null,
          icon: FilledCircleButton.sendIcon,
        )
      : null;

  Widget? _stop(ApolloColors colors, {required bool canStop}) {
    if (!widget.isWorking || widget.onStop == null) return null;
    return FilledCircleButton(
      key: const ValueKey<String>('stop-response'),
      label: 'Stop response',
      background: colors.bubble,
      foreground: colors.bubbleInk,
      onPressed: canStop ? () => unawaited(widget.onStop!()) : null,
      icon: (color) => DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
        child: const SizedBox(width: 12, height: 12),
      ),
    );
  }

  Widget _buildInput(BuildContext context, {required double maxHeight}) {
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
      constraints: const BoxConstraints(minHeight: 40),
      child: Center(
        heightFactor: 1,
        child: TextFieldSemantics(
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
            textInputAction: _sendsFromKeyboardApp
                ? TextInputAction.send
                : null,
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
            decoration: borderlessInputDecoration(
              context,
              hint: _share != null
                  ? 'Ask about this'
                  : _attachments.isEmpty
                  ? widget.placeholder
                  : 'Add a caption',
              style: ApolloTypography.message(colors),
              contentPadding: const EdgeInsets.symmetric(vertical: 6),
            ),
          ),
        ),
      ),
    );
    final input = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _attachmentControl(context),
        const SizedBox(width: 6),
        Expanded(child: field),
        const SizedBox(width: 10),
        if (_send(colors) ?? _stop(colors, canStop: canStop) case final action?)
          action
        else if (widget.offersVoiceMessages)
          VoiceButton(
            enabled: !_busy && !widget.connectionSnapshot.isRelayUnreachable,
            recorder: () => AttachmentScope.of(context).recorder,
            onRecorded: _sendRecording,
            onError: (message) => setState(() => _localError = message),
          ),
      ],
    );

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
          : Actions(
              actions: {PasteTextIntent: _PasteAction(_paste)},
              child: AttachmentDropTarget(
                canDrop: () => _canAttach && _focusNode.canRequestFocus,
                onDrop: _attach,
                child: ListenableBuilder(
                  listenable: _focusNode,
                  builder: (context, child) =>
                      box(child!, focused: _focusNode.hasFocus),
                  child: input,
                ),
              ),
            ),
    );
  }
}

/// Looks for copied files before the text field pastes text.
final class _PasteAction(final Future<void> Function(VoidCallback) _paste)
    extends Action<PasteTextIntent> {
  @override
  void invoke(PasteTextIntent intent) {
    final pasteText = callingAction!;
    unawaited(_paste(() => pasteText.invoke(intent)));
  }
}

class const _PendingMessages({
  required final List<PendingChatMessage> messages,
  required final List<OutboxMessage> sending,
  required final String? editingId,
  required final Future<void> Function(PendingChatMessage)? onEdit,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final steers = <PendingChatMessage>[];
    final queued = <PendingChatMessage>[];
    for (final message in messages) {
      (message.isQueued ? queued : steers).add(message);
    }
    final queuedStart = steers.isEmpty ? 0 : 1;
    final sendingStart = queuedStart + queued.length;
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
        itemCount: sendingStart + sending.length,
        separatorBuilder: (_, _) =>
            Divider(height: 1, indent: 14, endIndent: 14, color: colors.line2),
        itemBuilder: (context, index) {
          if (index < queuedStart) return _SteeringGroup(messages: steers);
          if (index < sendingStart) {
            return _queuedRow(queued[index - queuedStart]);
          }
          final message = sending[index - sendingStart];
          return _PendingRow(
            label: 'Sending',
            text: message.text,
            attachments: message.attachments,
          );
        },
      ),
    );
  }

  Widget _queuedRow(PendingChatMessage message) {
    final edit = onEdit;
    return _PendingRow(
      label: 'Queued',
      text: message.text,
      attachments: message.attachments,
      action: _EditQueuedButton(
        editing: editingId == message.clientMessageId,
        onPressed: edit == null ? null : () => unawaited(edit(message)),
      ),
    );
  }
}

class const _SteeringGroup({required final List<PendingChatMessage> messages})
    extends StatelessWidget {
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
          for (final steer in messages)
            _PendingPreview(text: steer.text, attachments: steer.attachments),
        ],
      ),
    );
  }
}

class const _PendingRow({
  required final String label,
  required final String text,
  required final List<AttachmentMetadata> attachments,
  final Widget? action,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: 14,
        end: action == null ? 14 : 0,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          spacing: 8,
          children: [
            Icon(Icons.schedule_rounded, size: 16, color: colors.ink2),
            Text(
              label,
              style: ApolloTypography.sectionLabel(colors)
                  .copyWith(color: colors.ink2),
            ),
            if (attachments.isNotEmpty)
              Icon(Icons.attach_file_rounded, size: 15, color: colors.ink2),
            Expanded(
              child: _PendingPreview(text: text, attachments: attachments),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

class const _PendingPreview({
  required final String text,
  required final List<AttachmentMetadata> attachments,
}) extends StatelessWidget {
  static final _whitespace = RegExp(r'\s+');

  String get _preview {
    const limit = 160;
    final truncated = text.length > limit;
    final prefix = truncated
        ? text.substring(0, limit).characters.skipLast(1).toString()
        : text;
    final line = prefix.replaceAll(_whitespace, ' ').trim();
    if (truncated) return '$line…';
    if (line.isNotEmpty || attachments.isEmpty) return line;
    return attachments.first.name;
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

class const _EditQueuedButton({
  required final bool editing,
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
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

class const _AttachmentTray({
  required final double width,
  required final List<OutgoingAttachment> files,
  required final ValueChanged<int> onRemove,
}) extends StatelessWidget {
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
