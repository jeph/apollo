import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// An icon in a circle beside a title, with a [subtitle] in monospace.
class IconHeader extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColor,
    this.truncates = false,
    this.subtitleHeight = 17,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColor;

  /// Cuts the title off after two lines and the subtitle after one.
  final bool truncates;
  final double subtitleHeight;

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

class CodeBox extends StatelessWidget {
  const new({required this.text, this.textColor, super.key});

  final String text;
  final Color? textColor;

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

class PillButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;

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
class FilledCircleButton extends StatelessWidget {
  const new({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    required this.icon,
    super.key,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final Widget Function(Color color) icon;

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
