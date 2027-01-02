/// [needsApproval] is on, but the system waits for the user to allow it in its
/// own settings.
enum LoginItemState { off, on, needsApproval }

final class const LoginItemFailure() implements Exception;

/// Opens Apollo without a window when the user logs in. The system keeps this
/// setting, and the user can change it there too.
abstract interface class LoginItem() {
  Future<LoginItemState> state();

  /// Throws a [LoginItemFailure].
  Future<LoginItemState> turn({required bool on});

  Future<void> openSystemSettings();
}
