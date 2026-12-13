import 'dart:async';

import 'package:apollo/updates/domain/update_platform.dart';
import 'package:flutter/widgets.dart';

class UpdateScope extends StatefulWidget {
  const new({
    required this.updates,
    required this.onOpen,
    required this.child,
    this.onAvailable,
    this.now = DateTime.now,
    super.key,
  });

  final UpdatePlatform updates;
  final Widget child;
  final VoidCallback onOpen;
  final ValueChanged<String>? onAvailable;
  final DateTime Function() now;

  static UpdateView? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpdateView>();

  @override
  State<UpdateScope> createState() => _UpdateScopeState();
}

class UpdateView extends InheritedWidget {
  const new _({
    required this._owner,
    required this.status,
    required this.error,
    required this.busy,
    required super.child,
  });

  final _UpdateScopeState _owner;
  final UpdateStatus? status;
  final String? error;
  final bool busy;

  Duration get checkWait =>
      status?.nextManualCheck?.difference(_owner.widget.now()) ?? Duration.zero;

  void open() => _owner.widget.onOpen();

  void refresh() => _owner.refresh();

  void run(UpdateAction action) =>
      unawaited(_owner.perform((updates) => updates.run(action)));

  void preferences({required bool checks, required bool downloads}) =>
      unawaited(
        _owner.perform(
          (updates) =>
              updates.preferences(checks: checks, downloads: downloads),
        ),
      );

  @override
  bool updateShouldNotify(UpdateView oldWidget) =>
      status != oldWidget.status ||
      error != oldWidget.error ||
      busy != oldWidget.busy;
}

class _UpdateScopeState extends State<UpdateScope> with WidgetsBindingObserver {
  UpdateStatus? _status;
  String? _error;
  bool _busy = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.updates.listen(refresh);
    refresh();
  }

  @override
  void didUpdateWidget(UpdateScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updates == widget.updates) return;
    oldWidget.updates.listen(null);
    _status = null;
    _error = null;
    _busy = false;
    widget.updates.listen(refresh);
    refresh();
  }

  @override
  void dispose() {
    widget.updates.listen(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void refresh() => unawaited(_load());

  Future<void> _load() async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final revision = ++_revision;
    final updates = widget.updates;
    try {
      final report = await updates.status();
      if (!mounted || updates != widget.updates) return;
      if (revision == _revision) {
        setState(() {
          _status = report.status;
          _error = report.status.error;
        });
      }
      if (report.open) {
        widget.onOpen();
      } else if (report.status.version case final version?
          when report.announce) {
        widget.onAvailable?.call(version);
      }
    } on UpdateFailure catch (failure) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _status = null;
        _error = failure.message;
      });
    }
  }

  Future<void> perform(Future<void> Function(UpdatePlatform) command) async {
    if (_busy) return;
    final updates = widget.updates;
    setState(() => _busy = true);
    try {
      await command(updates);
      if (mounted && updates == widget.updates) await _load();
    } on UpdateFailure catch (failure) {
      if (!mounted || updates != widget.updates) return;
      _error = failure.message;
    } finally {
      if (mounted && updates == widget.updates) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => UpdateView._(
    owner: this,
    status: _status,
    error: _error,
    busy: _busy || (_status?.checking ?? false),
    child: widget.child,
  );
}
