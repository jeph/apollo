import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// An icon in a circle beside a title, with a [subtitle] in monospace.
class const IconHeader({
  required final IconData icon,
  required final String title,
  final String? subtitle,
  final Color? iconColor,

  /// Cuts the title off after two lines and the subtitle after one.
  final bool truncates = false,
  final double subtitleHeight = 17,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final overflow = truncates ? TextOverflow.ellipsis : null;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: colors.popSunk,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: iconColor ?? colors.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: ApolloTypography.body(colors).copyWith(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: truncates ? 2 : null,
                overflow: overflow,
              ),
              if (subtitle case final subtitle?)
                Text(
                  subtitle,
                  style: ApolloTypography.mono(colors).copyWith(
                    fontSize: 12.5,
                    height: subtitleHeight / 12.5,
                    color: colors.ink3,
                  ),
                  maxLines: truncates ? 1 : null,
                  overflow: overflow,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class const CodeBox({
  required final String text,
  final Color? textColor,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.popSunk,
        borderRadius: BorderRadius.circular(18),
      ),
      child: SelectableText(
        text,
        style: ApolloTypography.mono(colors).copyWith(
          fontSize: 13,
          height: 20 / 13,
          color: textColor ?? colors.ink,
        ),
      ),
    );
  }
}

class const PillButton({
  required final IconData icon,
  required final String label,
  required final Color background,
  required final Color foreground,
  required final VoidCallback? onPressed,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: BorderRadius.circular(20),
    child: ApolloInkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: foreground),
            const SizedBox(width: 8),
            Text(label, style: ApolloTypography.segmentLabel(foreground)),
          ],
        ),
      ),
    ),
  );
}

/// A round button that goes gray while [onPressed] is null.
class const FilledCircleButton({
  required final String label,
  required final Color background,
  required final Color foreground,
  required final VoidCallback? onPressed,
  required final Widget Function(Color color) icon,
  super.key,
}) extends StatelessWidget {
  static Widget sendIcon(Color color) =>
      Icon(Icons.arrow_upward_rounded, size: 20, color: color);

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final enabled = onPressed != null;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: enabled ? background : colors.line2,
            shape: const CircleBorder(),
            child: ApolloInkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: Center(child: icon(enabled ? foreground : colors.ink3)),
            ),
          ),
        ),
      ),
    );
  }
}

/// For a field that sits in a box of its own.
InputDecoration borderlessInputDecoration(
  BuildContext context, {
  required String hint,
  required TextStyle style,
  EdgeInsets contentPadding = EdgeInsets.zero,
  bool maintainHintSize = true,
}) => InputDecoration(
  isDense: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
  visualDensity: VisualDensity.standard,
  contentPadding: contentPadding,
  hintText: hint,
  hintStyle: style.copyWith(color: context.apolloColors.ink3),
  maintainHintSize: maintainHintSize,
);
