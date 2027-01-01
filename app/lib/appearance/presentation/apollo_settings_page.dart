import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Goes back to the page before, or closes the dialog that [pages] fill.
void popSettingsPage(NavigatorState pages) {
  if (pages.canPop()) {
    pages.pop();
  } else {
    Navigator.of(pages.context, rootNavigator: true).pop();
  }
}

class const ApolloSettingsPage({
  required final String title,
  required final List<Widget> children,
  super.key,
}) extends StatelessWidget {
  static const EdgeInsets padding = EdgeInsets.fromLTRB(14, 22, 14, 24);

  @override
  Widget build(BuildContext context) => ApolloSettingsScaffold(
    title: title,
    body: ListView(padding: padding, children: children),
  );
}

class const ApolloSettingsScaffold({
  required final String title,
  required final Widget body,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leadingWidth: 68,
      leading: Center(
        child: ApolloRoundIconButton(
          tooltip: 'Back',
          onPressed: () => popSettingsPage(Navigator.of(context)),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
      ),
    ),
    body: SafeArea(child: body),
  );
}

class const ApolloSettingDetail(
  final String text, {
  required final bool isError,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Semantics(
      liveRegion: isError,
      child: Text(
        text,
        style: ApolloTypography.caption(colors)
            .copyWith(color: isError ? colors.alert : colors.ink2),
      ),
    );
  }
}

class const ApolloSettingsNote(final String text, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: ApolloTypography.caption(colors).copyWith(color: colors.ink2),
      ),
    );
  }
}

class const ApolloSettingsEntry({
  required final String title,
  required final String subtitle,
  required final VoidCallback onTap,
  required final Widget trailing,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: ApolloGroupedCard(
        rows: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: Text(title, style: ApolloTypography.body(colors)),
            subtitle: ApolloSettingDetail(subtitle, isError: false),
            trailing: trailing,
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}

class const ApolloSwitchTile({
  required final String title,
  required final bool value,
  required final VoidCallback onToggle,
  final String? description,
  final String? error,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      title: Text(title, style: ApolloTypography.body(context.apolloColors)),
      subtitle: switch (error ?? description) {
        null => null,
        final detail => ApolloSettingDetail(detail, isError: error != null),
      },
      onTap: onToggle,
      trailing: ApolloSwitch(value: value, onChanged: (_) => onToggle()),
    ),
  );
}
