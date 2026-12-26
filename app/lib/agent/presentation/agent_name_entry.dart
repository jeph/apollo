import 'dart:async';

import 'package:apollo/agent/presentation/agent_name_controller.dart';
import 'package:apollo/agent/presentation/agent_name_dialog.dart';
import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:material_ui/material_ui.dart';

class const AgentNameEntry({super.key}) extends StatelessWidget {
  Future<void> _rename(BuildContext context, AgentNameController agent) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AgentNameDialog(initialName: agent.customName ?? ''),
    );
    if (name != null) await agent.rename(name);
  }

  @override
  Widget build(BuildContext context) {
    final agent = AgentNameScope.maybeOf(context);
    if (agent == null) return const SizedBox.shrink();
    return ApolloSettingsEntry(
      title: 'Agent name',
      subtitle: agent.name,
      trailing: Icon(
        Icons.edit_outlined,
        size: 20,
        color: context.apolloColors.ink2,
      ),
      onTap: () => unawaited(_rename(context, agent)),
    );
  }
}
