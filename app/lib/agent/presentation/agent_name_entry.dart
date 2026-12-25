import 'dart:async';

import 'package:apollo/agent/presentation/agent_name_controller.dart';
import 'package:apollo/agent/presentation/agent_name_dialog.dart';
import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

class AgentNameEntry extends StatelessWidget {
  const new({super.key});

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
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Material(
        color: colors.sunk,
        borderRadius: ApolloRadii.cardBorder,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text('Agent name', style: ApolloTypography.body(colors)),
          subtitle: Text(agent.name, style: ApolloTypography.caption(colors)),
          trailing: Icon(Icons.edit_outlined, size: 20, color: colors.ink2),
          onTap: () => unawaited(_rename(context, agent)),
        ),
      ),
    );
  }
}
