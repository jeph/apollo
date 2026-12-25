import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

class ApolloInkWell extends InkWell {
  const new({
    required super.onTap,
    required super.child,
    super.borderRadius,
    super.customBorder,
    super.onLongPress,
    super.onSecondaryTap,
    super.onHover,
    super.key,
  }) : super(mouseCursor: WidgetStateMouseCursor.clickable);
}

enum ApolloButtonVariant { primary, soft, quiet, danger }

class ApolloButton extends StatelessWidget {
  const new({
    required this.label,
    required this.onPressed,
    this.variant = ApolloButtonVariant.primary,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final ApolloButtonVariant variant;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = _resolveStyle(colors);
    final isDisabled = onPressed == null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        minHeight: style.height,
      ),
      child: Material(
        color: style.background,
        borderRadius: ApolloRadii.buttonBorder,
        child: ApolloInkWell(
          onTap: onPressed,
          borderRadius: ApolloRadii.buttonBorder,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Opacity(
              opacity: isDisabled ? 0.45 : 1,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    IconTheme(
                      data: IconThemeData(color: style.foreground, size: 20),
                      child: icon!,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: style.textStyle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  ({Color background, Color foreground, double height, TextStyle textStyle})
  _resolveStyle(ApolloColors colors) {
    return switch (variant) {
      ApolloButtonVariant.primary => (
        background: colors.accent,
        foreground: colors.accentInk,
        height: 58,
        textStyle: ApolloTypography.buttonLabel(colors.accentInk),
      ),
      ApolloButtonVariant.soft => (
        background: colors.sunk,
        foreground: colors.ink,
        height: 58,
        textStyle: ApolloTypography.buttonLabel(colors.ink),
      ),
      ApolloButtonVariant.quiet => (
        background: Colors.transparent,
        foreground: colors.ink2,
        height: 46,
        textStyle: ApolloTypography.quietButtonLabel(colors.ink2),
      ),
      ApolloButtonVariant.danger => (
        background: Colors.transparent,
        foreground: colors.alert,
        height: 46,
        textStyle: ApolloTypography.quietButtonLabel(colors.alert),
      ),
    };
  }
}

class ApolloRoundIconButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.transparent = false,
    super.key,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Material(
          color: transparent ? Colors.transparent : colors.sunk,
          shape: const CircleBorder(),
          child: ApolloInkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Center(
              child: IconTheme(
                data: IconThemeData(color: colors.ink, size: 22),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

@immutable
final class ApolloSegmentOption<T> {
  const new({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

class ApolloSegmentedControl<T> extends StatelessWidget {
  const new({
    required this.options,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<ApolloSegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: ApolloRadii.cardBorder,
      ),
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: _SegmentItem<T>(
                option: options[i],
                isSelected: options[i].value == selected,
                onTap: () => onChanged(options[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentItem<T> extends StatelessWidget {
  const new({
    required this.option,
    required this.isSelected,
    required this.onTap,
  });

  final ApolloSegmentOption<T> option;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final foreground = isSelected ? colors.bubbleInk : colors.ink2;

    return Semantics(
      button: true,
      selected: isSelected,
      label: option.label,
      child: Material(
        color: isSelected ? colors.bubble : Colors.transparent,
        borderRadius: ApolloRadii.segmentBorder,
        child: ApolloInkWell(
          onTap: onTap,
          borderRadius: ApolloRadii.segmentBorder,
          child: SizedBox(
            height: 42,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (option.icon != null) ...[
                  Icon(option.icon, size: 16, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ApolloTypography.segmentLabel(foreground),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ApolloGroupedCard extends StatelessWidget {
  const new({required this.rows, super.key});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Material(
      color: colors.sunk,
      borderRadius: ApolloRadii.cardBorder,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: colors.line),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class ApolloSwitch extends StatelessWidget {
  const new({required this.value, required this.onChanged, super.key});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Semantics(
      toggled: value,
      child: ApolloInkWell(
        borderRadius: ApolloRadii.switchTrackBorder,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 48,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? colors.accent : colors.line2,
            borderRadius: ApolloRadii.switchTrackBorder,
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 160),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: value ? colors.accentInk : colors.ink2,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ApolloInfoRow extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.isMono = false,
    this.valueLeading,
    this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final bool isMono;
  final Widget? valueLeading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final valueStyle = isMono
        ? ApolloTypography.mono(colors)
        : ApolloTypography.rowValue(colors);

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: ApolloTypography.body(colors)),
          const SizedBox(width: 12),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (valueLeading != null) ...[
                  valueLeading!,
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }
    return ApolloInkWell(onTap: onTap, child: content);
  }
}

enum ApolloHermesDotStyle { accent, muted, outline }

class ApolloHermesDot extends StatelessWidget {
  const new({this.style = ApolloHermesDotStyle.accent, super.key});

  final ApolloHermesDotStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final fill = switch (style) {
      ApolloHermesDotStyle.accent => colors.accent,
      ApolloHermesDotStyle.muted => colors.ink3,
      ApolloHermesDotStyle.outline => null,
    };
    final size = fill == null ? 10.0 : 8.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: fill == null ? Border.all(color: colors.ink3, width: 2) : null,
      ),
    );
  }
}
