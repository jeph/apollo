import 'package:apollo/agent/domain/agent_name.dart';
import 'package:apollo/agent/presentation/agent_name_controller.dart';
import 'package:flutter/widgets.dart';

class AgentNameScope extends InheritedNotifier<AgentNameController> {
  const new({required super.notifier, required super.child, super.key});

  static AgentNameController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AgentNameScope>()?.notifier;
}

extension AgentNameContext on BuildContext {
  /// For text about the agent. The app itself is always called Apollo.
  String get agentName =>
      AgentNameScope.maybeOf(this)?.name ?? defaultAgentName;
}
