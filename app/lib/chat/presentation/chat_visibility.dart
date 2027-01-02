import 'dart:async';

import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

bool isChatVisible(AppLifecycleState? state) =>
    state == AppLifecycleState.resumed ||
    (isDesktop && state == AppLifecycleState.inactive);

enum ChatSurface { app, bubble, assistant }

final class ChatVisibility(
  final void Function(VisibleChats) _send, {

  /// Whether the assistant has a window of its own beside the app's.
  required final bool _hasWindows,
}) {
  final _rows = <Object, ({String id, ChatSurface surface})>{};
  String? _primary;
  String? _overlay;
  bool _expanded = false;
  String? _assistant;
  bool _assistantOpen = false;
  bool _isInApp = false;
  String? _live;
  String? _telling;
  String? _screen;
  bool _canControlAndroid = false;
  bool _isScreenInUse = false;
  bool _foreground = false;
  ({String? screen, bool canControl, String? telling}) _sent = (
    screen: null,
    canControl: false,
    telling: null,
  );
  Set<String> _open = const {};
  Set<String> _previews = const {};
  bool _scheduled = false;

  void primary(String? id, {required bool foreground}) {
    _primary = id;
    _foreground = foreground;
    _schedule();
  }

  void overlay(String? id, {required bool expanded}) {
    _overlay = id;
    _expanded = expanded;
    _schedule();
  }

  /// Without windows, nothing behind an open assistant counts as visible, also
  /// when it [isInApp] and a part of the page can be seen.
  ///
  /// [screen] is the chat Hermes may look at the screen for. While the screen
  /// is in use, Hermes still waits for an answer that has to go out first.
  ///
  /// [live] is the chat of a Live call. It counts as visible, without windows
  /// only while nothing else is. Only the voice brings the news of the chat in
  /// [telling].
  void assistant(
    String? id, {
    required bool open,
    bool isInApp = false,
    String? screen,
    bool canControlAndroid = false,
    bool isScreenInUse = false,
    String? live,
    String? telling,
  }) {
    _assistant = id;
    _assistantOpen = open;
    _isInApp = isInApp;
    _screen = screen;
    _canControlAndroid = canControlAndroid;
    _isScreenInUse = isScreenInUse;
    _live = live;
    _telling = telling;
    _schedule();
  }

  void _row(Object owner, String? id, ChatSurface surface) {
    if (id == null) {
      _rows.remove(owner);
    } else {
      _rows[owner] = (id: id, surface: surface);
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_publish);
  }

  String? _chatOn(ChatSurface surface) => switch (surface) {
    ChatSurface.app => _primary,
    ChatSurface.bubble => _overlay,
    ChatSurface.assistant => _assistant,
  };

  void _publish() {
    _scheduled = false;
    final behind = _expanded ? ChatSurface.bubble : ChatSurface.app;
    final surfaces = {
      if (_assistantOpen && (_foreground || _hasWindows)) ChatSurface.assistant,
      if (_foreground && (!_assistantOpen || _hasWindows)) behind,
    };
    final shown = {for (final surface in surfaces) ?_chatOn(surface)};
    final open = {...shown, if (_hasWindows || shown.isEmpty) ?_live};
    final previews = {
      for (final row in _rows.values)
        if (surfaces.contains(row.surface) && !open.contains(row.id)) row.id,
    };
    // Without a sheet over another app, a phone that shows Apollo shows nothing
    // else.
    final isOverApps = _assistantOpen && !_isInApp;
    final showsOnlyApollo = _foreground && !isOverApps && !_hasWindows;
    final screen = showsOnlyApollo && !_isScreenInUse ? null : _screen;
    final canControl = screen != null && _canControlAndroid;
    final next = (screen: screen, canControl: canControl, telling: _telling);
    if (_sent == next &&
        setEquals(_open, open) &&
        setEquals(_previews, previews)) {
      return;
    }
    _sent = next;
    _open = open;
    _previews = previews;
    _send(
      VisibleChats(
        conversationIds: open,
        previews: previews,
        screenConversationId: screen,
        canControlAndroid: canControl,
        tellingConversationId: _telling,
      ),
    );
  }
}

class const PreviewVisibility({
  required final ChatVisibility visibility,
  required final String conversationId,
  required final ChatSurface surface,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<PreviewVisibility> createState() => _PreviewVisibilityState();
}

class _PreviewVisibilityState() extends State<PreviewVisibility> {
  ScrollPosition? _position;
  bool _current = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _position?.removeListener(_schedule);
    _position = Scrollable.of(context).position..addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(PreviewVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visibility != widget.visibility) {
      oldWidget.visibility._row(this, null, oldWidget.surface);
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      final viewport = RenderAbstractViewport.of(box);
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final visible =
          _current &&
          top < _position!.viewportDimension &&
          top + box.size.height > 0;
      widget.visibility._row(
        this,
        visible ? widget.conversationId : null,
        widget.surface,
      );
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_schedule);
    widget.visibility._row(this, null, widget.surface);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class const VisibleChatBuilder({
  required final Listenable listenable,
  required final WidgetBuilder builder,

  /// What [builder] shows of [listenable]. While this stays equal, changes of
  /// [listenable] don't rebuild it.
  final Object? Function()? select,
  super.key,
}) extends StatefulWidget {
  @override
  State<VisibleChatBuilder> createState() => _VisibleChatBuilderState();
}

class _VisibleChatBuilderState() extends State<VisibleChatBuilder> {
  bool _visible = false;
  Object? _selected;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(VisibleChatBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable == widget.listenable) return;
    oldWidget.listenable.removeListener(_changed);
    widget.listenable.addListener(_changed);
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!_visible) return;
    final select = widget.select;
    if (select != null && select() == _selected) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _visible = TickerMode.valuesOf(context).enabled;
    _selected = widget.select?.call();
    return widget.builder(context);
  }
}

class const ViewportTickerMode({required final Widget child, super.key})
    extends StatefulWidget {
  @override
  State<ViewportTickerMode> createState() => _ViewportTickerModeState();
}

class _ViewportTickerModeState() extends State<ViewportTickerMode> {
  ScrollNotificationObserverState? _observer;
  bool _scheduled = false;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = TickerMode.valuesOf(context).enabled
        ? ScrollNotificationObserver.maybeOf(context)
        : null;
    if (_observer == observer) return;
    _observer?.removeListener(_onScroll);
    _observer = observer;
    observer?.addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification notification) {
    if (notification.depth == 0) _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_scheduled || _observer == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _observer == null) return;
      final box = context.findRenderObject()! as RenderBox;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
      final visible = viewport.paintBounds.overlaps(origin & box.size);
      if (visible != _visible) setState(() => _visible = visible);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    _scheduleCheck();
    return TickerMode(enabled: _visible, child: widget.child);
  }
}
