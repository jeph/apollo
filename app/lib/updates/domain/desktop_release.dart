import 'package:apollo/updates/domain/update_platform.dart';

const _component = '(0|[1-9][0-9]{0,8})';
final _version = RegExp('^$_component\\.$_component\\.$_component\$');
final _digest = RegExp(r'^sha256:[a-f0-9]{64}$');
const invalidRelease = UpdateFailure('Couldn’t verify the GitHub release.');

bool isNewerRelease(String version, String installed) {
  final candidate = _version.firstMatch(version);
  final current = _version.firstMatch(installed);
  if (candidate == null || current == null) throw invalidRelease;
  for (var i = 1; i <= 3; i++) {
    final difference = int.parse(candidate[i]!) - int.parse(current[i]!);
    if (difference != 0) return difference > 0;
  }
  return false;
}

abstract interface class DesktopPackages {
  bool get browserDownload;
  Future<bool> ready(DesktopRelease release);
  Future<void> discard();
  Future<void> download(DesktopRelease release, void Function(int) progress);
  Future<bool> open(DesktopRelease release);
}

final class DesktopRelease {
  new({
    required this.version,
    required this.size,
    required this.digest,
    required this.notes,
  }) {
    if (!_version.hasMatch(version) ||
        size <= 0 ||
        size > 512 * 1024 * 1024 ||
        !_digest.hasMatch(digest)) {
      throw invalidRelease;
    }
  }

  final String version;
  final int size;
  final String digest;
  final String notes;
}
