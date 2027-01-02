import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/notifications/domain/local_notifications.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:material_ui/material_ui.dart';

typedef NotificationSetting = ({
  LocalNotifications service,
  VoidCallback onAllowed,
});

class const NotificationSwitch({
  required final NotificationSetting setting,
  required final PairedGateway gateway,
  super.key,
}) extends StatefulWidget {
  @override
  State<NotificationSwitch> createState() => _NotificationSwitchState();
}

class _NotificationSwitchState() extends State<NotificationSwitch> {
  bool _busy = false;
  bool _denied = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !widget.setting.service.allowed && !_denied) return;
    try {
      final enabled = await widget.setting.service.isEnabled();
      if (mounted && !_busy) setState(() => _denied = !enabled);
    } on MessagingUnavailable {
      return;
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    _busy = true;
    final (:service, :onAllowed) = widget.setting;
    try {
      if (service.allowed) {
        await service.forget(widget.gateway);
        _denied = false;
      } else {
        _denied = !await service.allow(widget.gateway);
        if (!_denied) onAllowed();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _settings() async {
    try {
      await widget.setting.service.openSettings();
    } on MessagingUnavailable {
      return;
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22),
    child: ApolloGroupedCard(
      rows: [
        ApolloSwitchTile(
          title: 'Allow notifications',
          description: 'While Apollo is running and connected to Hermes',
          value: widget.setting.service.allowed,
          onToggle: () => unawaited(_toggle()),
          error: _denied ? 'Notifications are off in System Settings.' : null,
        ),
        if (_denied)
          TextButton(onPressed: _settings, child: const Text('Open settings')),
      ],
    ),
  );
}
