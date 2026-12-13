enum UpdatePhase { idle, downloading, ready, installing }

enum UpdateAction { check, download, install, permission }

typedef UpdateStatus = ({
  String installed,
  bool checks,
  bool downloads,
  bool allowed,
  DateTime? checked,
  bool checking,
  DateTime? nextManualCheck,
  String? version,
  int? size,
  String? notes,
  UpdatePhase phase,
  int? progress,
  String? error,
});

typedef UpdateReport = ({UpdateStatus status, bool open, bool announce});

final class UpdateFailure implements Exception {
  const new(this.message);

  final String message;
}

abstract interface class UpdatePlatform {
  void listen(void Function()? onChanged);
  Future<UpdateReport> status();
  Future<void> run(UpdateAction action);
  Future<void> preferences({required bool checks, required bool downloads});
}
