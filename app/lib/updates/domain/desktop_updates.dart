import 'dart:async';

import 'package:apollo/updates/domain/desktop_release.dart';
import 'package:apollo/updates/domain/update_platform.dart';

const _daily = Duration(days: 1);
const _cooldown = Duration(minutes: 1);
const _checkError =
    'Couldn’t check GitHub. Check your connection and try again.';

typedef DesktopUpdateState = ({
  String installed,
  bool checks,
  bool downloads,
  DateTime? checked,
  DateTime? attempt,
  DateTime? manual,
  DesktopRelease? release,
});

abstract interface class DesktopUpdateStore {
  Future<DesktopUpdateState?> load();
  Future<void> save(DesktopUpdateState state);
  Future<String?> lastAnnouncement();
  Future<void> announce(String version);
}

final class DesktopUpdates implements UpdatePlatform {
  new({
    required this.installedVersion,
    required this.store,
    required this.latestRelease,
    required this.packages,
    required this.now,
  });

  final Future<String?> Function() installedVersion;
  final DesktopUpdateStore store;
  final Future<DesktopRelease?> Function(String installed) latestRelease;
  final DesktopPackages packages;
  final DateTime Function() now;

  void Function()? _changed;
  Timer? _timer;
  Future<void>? _loading;
  late String _installed;
  bool _checks = true;
  bool _downloads = false;
  DateTime? _checked;
  DateTime? _attempt;
  DateTime? _manual;
  String? _announced;
  DesktopRelease? _release;
  UpdatePhase _phase = UpdatePhase.idle;
  bool _checking = false;
  int? _progress;
  String? _error;

  @override
  void listen(void Function()? onChanged) {
    _changed = onChanged;
    _timer?.cancel();
  }

  Future<void> _load() async {
    final version = await installedVersion();
    if (version == null || version.isEmpty) {
      throw const UpdateFailure('Couldn’t read the installed Apollo version.');
    }
    _installed = version.split('+').first;
    final saved = await store.load();
    if (saved == null) return;
    _checks = saved.checks;
    _downloads = saved.downloads && !packages.browserDownload;
    if (saved.installed != _installed) {
      if (!packages.browserDownload) await packages.discard();
      return;
    }
    _checked = saved.checked;
    _attempt = saved.attempt;
    _manual = saved.manual;
    if (_attempt != _checked) _error = _checkError;
    final release = saved.release;
    if (release == null || !isNewerRelease(release.version, _installed)) return;
    _release = release;
    if (!packages.browserDownload && await packages.ready(release)) {
      _phase = UpdatePhase.ready;
    }
    _announced = await store.lastAnnouncement();
  }

  Future<void> _save() => store.save((
    installed: _installed,
    checks: _checks,
    downloads: _downloads,
    checked: _checked,
    attempt: _attempt,
    manual: _manual,
    release: _release,
  ));

  DateTime? _deadline(DateTime? start, Duration interval) {
    if (start == null) return null;
    final elapsed = now().difference(start);
    return elapsed.isNegative || elapsed >= interval
        ? null
        : start.add(interval);
  }

  void _schedule() {
    _timer?.cancel();
    if (!_checks ||
        _changed == null ||
        _checking ||
        _phase == UpdatePhase.downloading) {
      return;
    }
    final interval = _attempt == _checked ? _daily : const Duration(hours: 1);
    final delay = _deadline(_attempt, interval)?.difference(now());
    _timer = Timer(
      delay ?? Duration.zero,
      () => unawaited(_check(automatic: true)),
    );
  }

  @override
  Future<UpdateReport> status() async {
    try {
      await (_loading ??= _load());
    } on Exception {
      _loading = null;
      throw const UpdateFailure('Couldn’t read the update status. Try again.');
    }
    if (_timer?.isActive != true) _schedule();
    final release = _release;
    final announce =
        _checks && release != null && _announced != release.version;
    if (announce) await _announce(release.version);
    return (
      status: (
        installed: _installed,
        checks: _checks,
        downloads: _downloads,
        allowed: true,
        checked: _checked,
        checking: _checking,
        nextManualCheck: _deadline(_manual, _cooldown),
        version: release?.version,
        size: release?.size,
        notes: release?.notes,
        phase: _phase,
        progress: _progress,
        error: _error,
      ),
      open: false,
      announce: announce,
    );
  }

  Future<void> _announce(String version) async {
    _announced = version;
    try {
      await store.announce(version);
    } on Exception {
      _error = 'Couldn’t save the update reminder.';
    }
  }

  @override
  Future<void> preferences({
    required bool checks,
    required bool downloads,
  }) async {
    _checks = checks;
    _downloads = downloads && !packages.browserDownload;
    try {
      await _save();
    } on Exception {
      throw const UpdateFailure('Couldn’t save update settings. Try again.');
    } finally {
      _schedule();
    }
    if (checks && _downloads && _deadline(_attempt, _daily) != null) {
      await _download();
    }
  }

  @override
  Future<void> run(UpdateAction action) async {
    if (_checking || _phase == UpdatePhase.downloading) return;
    switch (action) {
      case UpdateAction.check:
        if (_deadline(_manual, _cooldown) == null) {
          await _check(automatic: false);
        }
      case UpdateAction.download:
        await _download();
      case UpdateAction.install:
        await _open();
      case UpdateAction.permission:
        throw const UpdateFailure(
          'Desktop updates need no install permission.',
        );
    }
  }

  Future<void> _check({required bool automatic}) async {
    _timer?.cancel();
    _checking = true;
    _attempt = now();
    if (!automatic) _manual = _attempt;
    _changed?.call();
    try {
      final latest = await latestRelease(_installed);
      if (!packages.browserDownload &&
          _release != null &&
          _release?.digest != latest?.digest) {
        await packages.discard();
        _phase = UpdatePhase.idle;
      }
      _release = latest;
      _checked = _attempt;
      _error = null;
      if (!automatic && latest != null) await _announce(latest.version);
    } on UpdateFailure catch (failure) {
      _error = failure.message;
    } on Exception {
      _error = _checkError;
    }
    try {
      await _save();
    } on Exception {
      _error = 'Couldn’t save the update status.';
    }
    _checking = false;
    _changed?.call();
    if (_checks && _downloads && _error == null) await _download();
    _schedule();
  }

  Future<void> _download() async {
    final release = _release;
    if (release == null || _phase != UpdatePhase.idle) return;
    _timer?.cancel();
    if (!packages.browserDownload) _phase = UpdatePhase.downloading;
    _error = null;
    _changed?.call();
    try {
      await packages.download(release, (percent) {
        if (_progress == percent) return;
        _progress = percent;
        _changed?.call();
      });
      if (!packages.browserDownload) _phase = UpdatePhase.ready;
    } on UpdateFailure catch (failure) {
      _error = failure.message;
    } on Exception {
      _error = 'Download failed. Check your connection and available space.';
    } finally {
      if (_phase != UpdatePhase.ready) _phase = UpdatePhase.idle;
      _progress = null;
      _changed?.call();
      _schedule();
    }
  }

  Future<void> _open() async {
    final release = _release;
    if (release == null || _phase != UpdatePhase.ready) return;
    const openError = 'Couldn’t open the downloaded update. Try again.';
    _timer?.cancel();
    _error = null;
    try {
      if (!await packages.open(release)) _error = openError;
    } on UpdateFailure catch (failure) {
      _phase = UpdatePhase.idle;
      _error = failure.message;
      try {
        await packages.discard();
      } on Exception {
        _error = 'Couldn’t remove the damaged update. Check file permissions.';
      }
    } on Exception {
      _error = openError;
    } finally {
      _schedule();
    }
  }
}
