import 'package:apollo/agent/domain/agent_name.dart';
import 'package:apollo/agent/domain/agent_name_repository.dart';
import 'package:flutter/foundation.dart';

final class AgentNameController extends ChangeNotifier {
  new(this._repository);

  final AgentNameRepository _repository;
  String? _customName;

  String get name => _customName ?? defaultAgentName;

  /// Null while the agent has its default name.
  String? get customName => _customName;

  Future<void> load() async => _show(await _repository.load());

  Future<void> rename(String raw) async {
    final name = customAgentName(raw);
    if (name == _customName) return;
    _show(name);
    await _repository.save(name);
  }

  void _show(String? name) {
    if (name == _customName) return;
    _customName = name;
    notifyListeners();
  }
}
