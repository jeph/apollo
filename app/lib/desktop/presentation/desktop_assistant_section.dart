import 'dart:async';

import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/login_item.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/desktop/presentation/shortcut_keys.dart';
import 'package:apollo/desktop/presentation/shortcut_row.dart';
import 'package:material_ui/material_ui.dart';

typedef DesktopAssistantPorts = ({
  AssistantSwitchController assistant,
  AssistantShortcut shortcut,
  LoginItem loginItem,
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
  late final AppLifecycleListener _lifecycle;
  LoginItemState? _loginItem;
  bool _failedToSwitch = false;
  bool _failedToChangeLogin = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_loadLoginItem()),
    );
    unawaited(_loadLoginItem());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _loadLoginItem() async {
    final state = await widget.ports.loginItem.state();
    if (mounted) setState(() => _loginItem = state);
  }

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

  Future<void> _toggleLoginItem() async {
    var state = _loginItem!;
    var failed = false;
    try {
      state = await widget.ports.loginItem.turn(
        on: state == LoginItemState.off,
      );
    } on LoginItemFailure {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _loginItem = state;
      _failedToChangeLogin = failed;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.ports.assistant,
      widget.ports.shortcut,
    ]),
    builder: (context, _) => ApolloGroupedCard(
      rows: [
        _assistantRow(),
        ShortcutRow(
          shortcut: widget.ports.shortcut,
          systemName: widget.system.name,
        ),
        if (_loginItem case final state?) _loginItemRow(state),
      ],
    ),
  );

  Widget _assistantRow() => ApolloSettingRow(
    icon: Icons.chat_bubble_outline_rounded,
    title: 'Assistant',
    description:
        'Press ${describeKeys(widget.ports.shortcut.keys)} to ask '
        '${context.agentName}',
    error: _failedToSwitch ? _saveFailure : null,
    onTap: _toggleAssistant,
    trailing: ApolloSwitch(
      value: widget.ports.assistant.isOn,
      onChanged: (_) => _toggleAssistant(),
    ),
  );

  Widget _loginItemRow(LoginItemState state) {
    final needsApproval = state == LoginItemState.needsApproval;
    return ApolloSettingRow(
      icon: Icons.login_rounded,
      title: 'Open at login',
      description: needsApproval
          ? 'Requires ${widget.system.name}’s permission'
          : widget.ports.assistant.isOn
          ? 'Starts without a window'
          : null,
      error: _failedToChangeLogin ? _saveFailure : null,
      onTap: _toggleLoginItem,
      trailing: ApolloSwitch(
        value: state != LoginItemState.off,
        onChanged: (_) => _toggleLoginItem(),
      ),
      action: needsApproval
          ? (
              label: 'Open settings',
              onPressed: () =>
                  unawaited(widget.ports.loginItem.openSystemSettings()),
            )
          : null,
    );
  }
}

const _saveFailure = 'Couldn’t save this setting. Try again.';
