import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:apollo/updates/presentation/update_scope.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openUpdates(NavigatorState navigator) => navigator.push<void>(
  MaterialPageRoute<void>(builder: (_) => const _UpdateScreen()),
);

String _summary(UpdateView view) {
  final status = view.status;
  if (status == null) return view.error ?? 'Loading…';
  return switch (status.phase) {
    UpdatePhase.checking => 'Checking for updates…',
    UpdatePhase.downloading => switch (status.progress) {
      null => 'Downloading…',
      final progress => 'Downloading · $progress%',
    },
    UpdatePhase.ready => 'Ready to install',
    UpdatePhase.installing => 'Installing…',
    UpdatePhase.idle when status.version != null => 'Update available',
    UpdatePhase.idle when view.error != null => 'Couldn’t check for updates',
    UpdatePhase.idle when status.checked == null => 'Not checked yet',
    UpdatePhase.idle => 'Up to date',
  };
}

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
          trailing: Icon(Icons.chevron_right_rounded, color: colors.ink2),
          onTap: () => unawaited(openUpdates(Navigator.of(context))),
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 22, 14, 24),
          children: [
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
        ),
      ),
    );
  }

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
              if (view.error case final error?) ...[
                const SizedBox(height: 8),
                Text(
                  error,
                  style: ApolloTypography.message(colors)
                      .copyWith(color: colors.alert),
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
          if (permission)
            _button('Open settings', UpdateAction.permission)
          else if (ready)
            _button('Install', UpdateAction.install)
          else if (status.version != null)
            _button('Update now', UpdateAction.download),
          _button(
            'Check now',
            UpdateAction.check,
            quiet: status.version != null,
          ),
        ],
      ],
    );
  }

  Widget _button(String label, UpdateAction action, {bool quiet = false}) =>
      ApolloButton(
        label: label,
        variant: quiet
            ? ApolloButtonVariant.quiet
            : ApolloButtonVariant.primary,
        onPressed: view.busy ? null : () => view.run(action),
      );
}

class _Preferences extends StatelessWidget {
  const new({required this.view, required this.status});

  final UpdateView view;
  final UpdateStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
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
                'Auto-download on Wi-Fi',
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
          child: Text(
            'Apollo checks GitHub for new releases. You choose when to '
            'install each update.',
            style: ApolloTypography.caption(colors),
          ),
        ),
      ],
    );
  }
}
