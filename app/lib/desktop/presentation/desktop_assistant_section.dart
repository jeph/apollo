import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

typedef DesktopAssistantPorts = ({
  AssistantSwitchController assistant,
  ValueListenable<bool> isShortcutRefused,
});

class const DesktopAssistantSection({
  required final DesktopAssistantPorts ports,
  required final AssistantSystem system,
  super.key,
}) extends StatefulWidget {
  @override
  State<DesktopAssistantSection> createState() =>
      _DesktopAssistantSectionState();
}

class _DesktopAssistantSectionState() extends State<DesktopAssistantSection> {
  bool _failedToSwitch = false;

  Future<void> _toggleAssistant() async {
    final assistant = widget.ports.assistant;
    var failed = false;
    try {
      await assistant.turn(on: !assistant.isOn);
    } on Exception {
      failed = true;
    }
    if (mounted) setState(() => _failedToSwitch = failed);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.ports.assistant,
      widget.ports.isShortcutRefused,
    ]),
    builder: (context, _) => ApolloGroupedCard(rows: [_assistantRow()]),
  );

  Widget _assistantRow() => ApolloSettingRow(
    icon: Icons.chat_bubble_outline_rounded,
    title: 'Assistant',
    description: '${widget.system.gesture} to ask ${context.agentName}',
    error: _failedToSwitch
        ? _saveFailure
        : widget.ports.isShortcutRefused.value
        ? '${widget.system.name} or another app already uses this shortcut.'
        : null,
    onTap: _toggleAssistant,
    trailing: ApolloSwitch(
      value: widget.ports.assistant.isOn,
      onChanged: (_) => _toggleAssistant(),
    ),
  );
}

const _saveFailure = 'Couldn’t save this setting. Try again.';
