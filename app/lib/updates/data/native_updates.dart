import 'package:apollo/updates/domain/update_platform.dart';
import 'package:flutter/services.dart';

final class NativeUpdates implements UpdatePlatform {
  const new(this._channel);

  final MethodChannel _channel;

  @override
  void listen(void Function()? onChanged) {
    if (onChanged == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged();
    });
  }

  @override
  Future<UpdateReport> status() async {
    final result = await _invoke<Object?>('status');
    if (result
        case {
              'installed': final String installed,
              'checks': final bool checks,
              'downloads': final bool downloads,
              'allowed': final bool allowed,
              'checking': final bool checking,
              'phase': final String phase,
            } &&
            final Map<Object?, Object?> data) {
      DateTime? timestamp(String key) {
        final millis = data[key] as int?;
        return millis == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(millis);
      }

      return (
        status: (
          installed: installed,
          checks: checks,
          downloads: downloads,
          allowed: allowed,
          checked: timestamp('checked'),
          checking: checking,
          nextManualCheck: timestamp('nextManualCheck'),
          version: data['version'] as String?,
          size: data['size'] as int?,
          notes: (data['notes'] as String?)?.trim(),
          phase: UpdatePhase.values.byName(phase),
          progress: data['progress'] as int?,
          error: data['error'] as String?,
        ),
        open: data['open'] == true,
        announce: data['announce'] == true,
      );
    }
    throw const UpdateFailure('Couldn’t read the update status. Try again.');
  }

  @override
  Future<void> run(UpdateAction action) => _invoke<void>(action.name);

  @override
  Future<void> preferences({required bool checks, required bool downloads}) =>
      _invoke<void>('preferences', {'checks': checks, 'downloads': downloads});

  Future<T?> _invoke<T>(String method, [Map<String, bool>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw UpdateFailure(
        error.message ?? 'Updates are unavailable. Try again.',
      );
    } on MissingPluginException {
      throw const UpdateFailure('Updates are unavailable on this device.');
    }
  }
}
