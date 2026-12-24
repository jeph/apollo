import 'dart:async';

import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

bool isChatVisible(AppLifecycleState? state) =>
    state == AppLifecycleState.resumed ||
    (isDesktop && state == AppLifecycleState.inactive);

enum ChatSurface { app, bubble, assistant }

final class ChatVisibility {
  new(this._send);

  final void Function({
    required String? conversationId,
    required Set<String> previews,
    required String? screenConversationId,
    required bool canControlPhone,
  })
  _send;
  final _rows = <Object, ({String id, ChatSurface surface})>{};
  String? _primary;
  String? _overlay;
  bool _expanded = false;
  String? _assistant;
  bool _assistantOpen = false;
  String? _live;
  String? _screen;
  bool _canControlPhone = false;
  bool _isScreenInUse = false;
  bool _foreground = false;
  String? _sent;
  Set<String> _previews = const {};
  String? _sentScreen;
  bool _sentControl = false;
  bool _scheduled = false;

  void primary(String? id, {required bool foreground}) {
    if (_primary == id && _foreground == foreground) return;
    _primary = id;
    _foreground = foreground;
    _schedule();
  }

  void overlay(String? id, {required bool expanded}) {
    if (_overlay == id && _expanded == expanded) return;
    _overlay = id;
    _expanded = expanded;
    _schedule();
  }

  /// An open assistant covers both the app and the bubble panel. [screen] is
  /// the chat Hermes may look at the screen for. While the screen is in use,
  /// Hermes still waits for an answer that has to go out first. [live] is the
  /// chat of a Live call, which counts as visible while nothing else is.
  void assistant(
    String? id, {
    required bool open,
    String? screen,
    bool canControlPhone = false,
    bool isScreenInUse = false,
    String? live,
  }) {
    if (_assistant == id &&
        _assistantOpen == open &&
        _screen == screen &&
        _canControlPhone == canControlPhone &&
        _isScreenInUse == isScreenInUse &&
        _live == live) {
      return;
    }
    _assistant = id;
    _assistantOpen = open;
    _screen = screen;
    _canControlPhone = canControlPhone;
    _isScreenInUse = isScreenInUse;
    _live = live;
    _schedule();
  }

  void _row(Object owner, String? id, ChatSurface surface) {
    if (id == null) {
      if (_rows.remove(owner) == null) return;
    } else {
      final row = (id: id, surface: surface);
      if (_rows[owner] == row) return;
      _rows[owner] = row;
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_publish);
  }

  void _publish() {
    _scheduled = false;
    final shown = !_foreground
        ? null
        : _assistantOpen
        ? _assistant
        : _expanded
        ? _overlay
        : _primary;
    final selected = shown ?? _live;
    final surface = _assistantOpen
        ? ChatSurface.assistant
        : _expanded
        ? ChatSurface.bubble
        : ChatSurface.app;
    final previews = <String>{
      if (_foreground)
        for (final row in _rows.values)
          if (row.surface == surface && row.id != selected) row.id,
    };
    // Without the sheet, a visible Apollo is itself what the screen shows.
    final screen = _assistantOpen || !_foreground || _isScreenInUse
        ? _screen
        : null;
    final canControl = screen != null && _canControlPhone;
    if (_sent == selected &&
        _sentScreen == screen &&
        _sentControl == canControl &&
        setEquals(_previews, previews)) {
      return;
    }
    _sent = selected;
    _sentScreen = screen;
    _sentControl = canControl;
    _previews = previews;
    _send(
      conversationId: selected,
      previews: previews,
      screenConversationId: screen,
      canControlPhone: canControl,
    );
  }
}

class PreviewVisibility extends StatefulWidget {
  const new({
    required this.visibility,
    required this.conversationId,
    required this.surface,
    required this.child,
    super.key,
  });

  final ChatVisibility visibility;
  final String conversationId;
  final ChatSurface surface;
  final Widget child;

  @override
  State<PreviewVisibility> createState() => _PreviewVisibilityState();
}

class _PreviewVisibilityState extends State<PreviewVisibility> {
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

class VisibleChatBuilder extends StatefulWidget {
  const new({
    required this.listenable,
    required this.builder,
    this.select,
    super.key,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  /// What [builder] shows of [listenable]. While this stays equal, changes of
  /// [listenable] don't rebuild it.
  final Object? Function()? select;

  @override
  State<VisibleChatBuilder> createState() => _VisibleChatBuilderState();
}

class _VisibleChatBuilderState extends State<VisibleChatBuilder> {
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

class ViewportTickerMode extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<ViewportTickerMode> createState() => _ViewportTickerModeState();
}

class _ViewportTickerModeState extends State<ViewportTickerMode> {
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

class AmbientTickerMode extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<AmbientTickerMode> createState() => _AmbientTickerModeState();
}

class _AmbientTickerModeState extends State<AmbientTickerMode>
    with WidgetsBindingObserver {
  late bool _active = isChatVisible(
    WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = isChatVisible(state);
    if (active != _active) {
      setState(() => _active = active);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TickerMode(enabled: _active, child: widget.child);
}
