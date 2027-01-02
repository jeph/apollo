import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/desktop/presentation/keyless_window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// A short text at the bottom of its window.
class const MessageWindow({
  required final ValueListenable<String> text,
  required final AppearanceController appearance,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => KeylessWindow(
    appearance: appearance,
    child: ValueListenableBuilder(
      valueListenable: text,
      builder: _buildMessage,
    ),
  );

  Widget _buildMessage(BuildContext context, String text, Widget? _) {
    final colors = context.apolloColors;
    return Align(
      alignment: Alignment.bottomCenter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.raise,
          borderRadius: const BorderRadius.all(Radius.circular(22)),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: ApolloTypography.buttonLabel(colors.ink),
          ),
        ),
      ),
    );
  }
}
