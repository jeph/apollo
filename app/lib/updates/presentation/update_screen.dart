import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

Future<void> openUpdates(NavigatorState navigator) {
  if (isDesktop) {
    return showDialog<void>(
      context: navigator.context,
      builder: (_) => const _UpdateScreen(),
    );
  }
  return navigator.push<void>(
    MaterialPageRoute<void>(builder: (_) => const _UpdateScreen()),
  );
}

String _summary(UpdateView view) {
  final status = view.status;
  if (status == null) return view.error ?? 'Loading…';
  return switch (status.phase) {
    UpdatePhase.downloading => switch (status.progress) {
      null => 'Downloading…',
      final progress => 'Downloading · $progress%',
    },
    UpdatePhase.ready => 'Ready to install',
    UpdatePhase.installing => 'Installing…',
    UpdatePhase.idle when status.version != null => 'Update available',
    UpdatePhase.idle when view.error != null => 'Check failed',
    UpdatePhase.idle when status.checked == null => 'Not checked yet',
    UpdatePhase.idle => 'Up to date',
  };
}

class UpdateSettingsButton extends StatelessWidget {
  const new({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final available = UpdateScope.maybeOf(context)?.status?.version != null;
    final tooltip = available ? 'Settings, update available' : 'Settings';
    return Badge(
      isLabelVisible: available,
      backgroundColor: context.apolloColors.accent,
      smallSize: _updateDotSize,
      child: isDesktop
          ? IconButton(
              tooltip: tooltip,
              onPressed: onPressed,
              icon: const Icon(Icons.tune_rounded, size: 20),
            )
          : ApolloRoundIconButton(
              tooltip: tooltip,
              onPressed: onPressed,
              icon: const Icon(Icons.tune_rounded),
            ),
    );
  }
}

const _updateDotSize = 9.0;

class UpdatesEntry extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final view = UpdateScope.maybeOf(context);
    if (view == null) return const SizedBox.shrink();
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Material(
        color: colors.sunk,
        borderRadius: ApolloRadii.cardBorder,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text('Updates', style: ApolloTypography.body(colors)),
          subtitle: Text(
            _summary(view),
            style: ApolloTypography.caption(colors),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              if (view.status?.version != null)
                Badge(
                  backgroundColor: colors.accent,
                  smallSize: _updateDotSize,
                ),
              Icon(Icons.chevron_right_rounded, color: colors.ink2),
            ],
          ),
          onTap: view.open,
        ),
      ),
    );
  }
}

class _UpdateScreen extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final view = UpdateScope.maybeOf(context)!;
    final colors = context.apolloColors;
    if (isDesktop) {
      return Dialog(
        insetPadding: const EdgeInsets.all(22),
        constraints: const BoxConstraints(maxWidth: 480),
        child: _content(context, view, colors),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Updates'),
        leadingWidth: 68,
        leading: Center(
          child: ApolloRoundIconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
        ),
      ),
      body: SafeArea(child: _content(context, view, colors)),
    );
  }

  Widget _content(BuildContext context, UpdateView view, ApolloColors colors) =>
      ListView(
        shrinkWrap: isDesktop,
        padding: isDesktop
            ? const EdgeInsets.all(24)
            : const EdgeInsets.fromLTRB(14, 22, 14, 24),
        children: [
          if (isDesktop) ...[
            Row(
              children: [
                Expanded(
                  child: Text('Updates', style: ApolloTypography.title(colors)),
                ),
                ApolloRoundIconButton(
                  tooltip: 'Close',
                  transparent: true,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (view.status case final status?) ...[
            ApolloGroupedCard(
              rows: [
                ApolloInfoRow(
                  label: 'Installed',
                  value: status.installed,
                  isMono: true,
                ),
                ApolloInfoRow(
                  label: 'Last checked',
                  value: _checked(context, status.checked),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _Release(view: view, status: status),
            const SizedBox(height: 22),
            _Preferences(view: view, status: status),
            if (status.notes case final notes? when notes.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
                child: Text(
                  'Release notes',
                  style: ApolloTypography.sectionLabel(colors),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SelectableText(
                  notes,
                  style: ApolloTypography.message(colors),
                ),
              ),
            ],
          ] else if (view.error case final error?) ...[
            Text(
              error,
              style: ApolloTypography.body(colors)
                  .copyWith(color: colors.alert),
            ),
            const SizedBox(height: 14),
            ApolloButton(label: 'Retry', onPressed: view.refresh),
          ] else
            const Center(child: CircularProgressIndicator()),
        ],
      );

  String _checked(BuildContext context, DateTime? checked) {
    if (checked == null) return 'Never';
    final date = MaterialLocalizations.of(context).formatShortDate(checked);
    final time = TimeOfDay.fromDateTime(checked).format(context);
    return '$date · $time';
  }
}

class _Release extends StatelessWidget {
  const new({required this.view, required this.status});

  final UpdateView view;
  final UpdateStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final ready = status.phase == UpdatePhase.ready;
    final idle = status.phase == UpdatePhase.idle;
    final permission = ready && !status.allowed;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final size = status.size;
    final sizeLabel = size == null
        ? ''
        : ' · ${(size / 1000000).toStringAsFixed(1)} MB';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_summary(view), style: ApolloTypography.title(colors)),
              if (status.version case final version?)
                Text(
                  'Apollo $version$sizeLabel',
                  style: ApolloTypography.rowValue(colors),
                ),
              if (mac && ready) ...[
                const SizedBox(height: 8),
                Text(
                  'Apollo will install this update when you quit.',
                  style: ApolloTypography.rowValue(colors),
                ),
              ],
              if (defaultTargetPlatform == TargetPlatform.windows &&
                  status.version != null) ...[
                const SizedBox(height: 8),
                SelectableText(
                  'Open the ZIP, quit Apollo, then extract the entire '
                  'Apollo folder to a new location and run '
                  'apollo.exe. The Windows build is unsigned.',
                  style: ApolloTypography.rowValue(colors),
                ),
              ],
              if (permission) ...[
                const SizedBox(height: 8),
                Text(
                  'Android needs permission to install this update. Turn on '
                  '“Allow from this source” for Apollo, then return here '
                  'and tap Install.',
                  style: ApolloTypography.rowValue(colors),
                ),
              ],
              if (!idle && !ready) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value:
                      status.phase == UpdatePhase.downloading &&
                          status.progress != null
                      ? status.progress! / 100
                      : null,
                ),
              ],
            ],
          ),
        ),
        if (idle || ready) ...[
          const SizedBox(height: 14),
          if (mac && status.version != null)
            _button('Update now', UpdateAction.install)
          else if (permission)
            _button('Open settings', UpdateAction.permission)
          else if (ready && isDesktop)
            _button('Open ZIP', UpdateAction.install)
          else if (ready)
            _button('Install', UpdateAction.install)
          else if (status.version != null)
            _button(switch (defaultTargetPlatform) {
              TargetPlatform.windows => 'Download update',
              _ => 'Update now',
            }, UpdateAction.download),
          if (!mac || status.version == null)
            _CheckButton(view: view, status: status),
        ],
      ],
    );
  }

  Widget _button(String label, UpdateAction action) => ApolloButton(
    label: label,
    onPressed: view.busy ? null : () => view.run(action),
  );
}

class _CheckButton extends StatefulWidget {
  const new({required this.view, required this.status});

  final UpdateView view;
  final UpdateStatus status;

  @override
  State<_CheckButton> createState() => _CheckButtonState();
}

class _CheckButtonState extends State<_CheckButton> {
  Timer? _timer;
  var _label = 'Check now';

  @override
  void initState() {
    super.initState();
    _scheduleLabel();
  }

  @override
  void didUpdateWidget(_CheckButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status.checking != oldWidget.status.checking ||
        widget.status.nextManualCheck != oldWidget.status.nextManualCheck) {
      _timer?.cancel();
      _scheduleLabel();
    }
  }

  void _scheduleLabel() {
    if (widget.status.checking) {
      _label = 'Check now';
      _timer = Timer(const Duration(milliseconds: 400), () {
        setState(() => _label = 'Checking…');
      });
    } else {
      _updateCountdown();
    }
  }

  void _updateCountdown() {
    final wait = widget.view.checkWait;
    if (wait <= Duration.zero) {
      _label = 'Check now';
      return;
    }
    final seconds = (wait.inMicroseconds / Duration.microsecondsPerSecond)
        .ceil();
    _label = 'Check in ${seconds}s';
    final untilNextSecond = wait - Duration(seconds: seconds - 1);
    _timer = Timer(untilNextSecond, () => setState(_updateCountdown));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    return ApolloButton(
      label: _label,
      variant: widget.status.version == null
          ? ApolloButtonVariant.primary
          : ApolloButtonVariant.quiet,
      onPressed: view.busy || view.checkWait > Duration.zero
          ? null
          : () => view.run(UpdateAction.check),
    );
  }
}

class _Preferences extends StatelessWidget {
  const new({required this.view, required this.status});

  final UpdateView view;
  final UpdateStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    Widget toggle(
      String label, {
      required bool value,
      required VoidCallback onTap,
    }) => MergeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(label, style: ApolloTypography.body(colors)),
          onTap: onTap,
          trailing: ApolloSwitch(value: value, onChanged: (_) => onTap()),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ApolloGroupedCard(
          rows: [
            toggle(
              'Check daily',
              value: status.checks,
              onTap: () => view.preferences(
                checks: !status.checks,
                downloads: status.downloads,
              ),
            ),
            if (status.checks)
              toggle(
                switch (defaultTargetPlatform) {
                  TargetPlatform.macOS => 'Install automatically',
                  TargetPlatform.windows => 'Download automatically',
                  _ => 'Auto-download on Wi-Fi',
                },
                value: status.downloads,
                onTap: () => view.preferences(
                  checks: status.checks,
                  downloads: !status.downloads,
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Semantics(
            liveRegion: view.error != null,
            child: Text(
              view.error ??
                  (mac && status.checks && status.downloads
                      ? 'Apollo downloads updates in the background and '
                            'installs them when you quit.'
                      : 'Apollo checks GitHub for new releases. You choose '
                            'when to install each update.'),
              style: ApolloTypography.caption(colors).copyWith(
                color: view.error == null ? colors.ink2 : colors.alert,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
