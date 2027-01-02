import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:apollo/shared/text_field_semantics.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _command = 'hermes apollo pair';
const _fieldRadius = BorderRadius.all(Radius.circular(14));

class const DesktopPairingLayout({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final split = size.width >= 800;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (split)
                SizedBox(
                  width: size.width * .44,
                  child: _PairingHero(size: size),
                ),
              Expanded(
                key: const ValueKey('pairing-form'),
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: split ? 384 : 390),
                      child: child,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class const _PairingHero({required final Size size}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final diameter = math.min(size.width * .37, size.height * .56);
    final inset = size.width * .05;
    final fontSize = size.width * .065;
    return ColoredBox(
      color: context.desktopRailColor,
      child: Stack(
        children: [
          Positioned(
            top: -diameter * .30,
            right: -math.min(inset, diameter * .2),
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.accent,
                boxShadow: [BoxShadow(color: colors.halo, spreadRadius: 52)],
              ),
            ),
          ),
          Positioned(
            left: inset,
            right: inset,
            top: size.height * .5,
            bottom: math.min(size.width * .09, size.height * .15),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Apollo',
                    style: ApolloTypography.wordmark(colors).copyWith(
                      fontSize: fontSize,
                      letterSpacing: -fontSize * .055,
                      height: 1.3,
                    ),
                  ),
                  Text(
                    'A direct line to your Hermes.',
                    style: ApolloTypography.lede(colors).copyWith(
                      color: colors.ink,
                      fontSize: size.width * .018,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class const DesktopPairingScreen({
  required final PairingController controller,
  required final Future<void> Function(String code) onSubmitCode,
  required final Future<void> Function() onErase,
  super.key,
}) extends StatefulWidget {
  @override
  State<DesktopPairingScreen> createState() => _DesktopPairingScreenState();
}

class _DesktopPairingScreenState() extends State<DesktopPairingScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Key _fieldKey = UniqueKey();
  bool _empty = false;
  bool _erasing = false;

  bool get _busy => switch (widget.controller.state) {
    PairingEntry(isPairing: true) => true,
    _ => _erasing,
  };

  String? get _error {
    if (_empty) return 'Enter the full pairing code from Hermes.';
    return switch (widget.controller.state) {
      PairingEntry(canRetry: true) =>
        'Couldn’t connect to Hermes. Check your connection and try again.',
      PairingEntry(:final inlineError) => inlineError,
      PairingExpired() =>
        'This code has expired or was already used. '
            'Run $_command again to get a new code.',
      PairingVersionMismatchState(:final mismatch) =>
        mismatch.pluginIsNewer
            ? 'Update Apollo to keep talking to this version of Hermes.'
            : 'Update your Hermes plugin to pair with this version of Apollo.',
      _ => null,
    };
  }

  @override
  void dispose() {
    _code
      ..clear()
      ..dispose();
    _focus.dispose();
    super.dispose();
  }

  void _discardCode() {
    _empty = false;
    _focus.unfocus();
    _code.clear();
    _fieldKey = UniqueKey();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || _busy) return;
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _code.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
    _clearError();
  }

  void _clearError() {
    if (_error == null) return;
    _empty = false;
    widget.controller.startPairing();
  }

  Future<void> _submit() async {
    if (_busy || !_code.value.composing.isCollapsed) return;
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _empty = true);
      _focus.requestFocus();
      return;
    }
    await widget.onSubmitCode(code);
    if (!mounted) return;
    if (widget.controller.state is PairingSuccess) {
      _code.clear();
      return;
    }
    if (widget.controller.state is PairingEntry) {
      _code.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _code.text.length,
      );
      _focus.requestFocus();
      return;
    }
    _discardCode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  Future<void> _erase() async {
    final confirmed = await SettingsScreen.confirmUnpair(context);
    if (!mounted || !confirmed) return;
    setState(() => _erasing = true);
    _discardCode();
    try {
      await widget.onErase();
    } finally {
      if (mounted) {
        setState(() => _erasing = false);
        _focus.requestFocus();
      }
    }
  }

  void _cancel() {
    _discardCode();
    widget.controller.cancelPairing();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final body = ApolloTypography.message(colors).copyWith(color: colors.ink2);
    final controller = widget.controller;
    final previous = controller.returnState;
    final revoked = previous is PairingRevoked;
    final checkAgain =
        previous is PairingVersionMismatchState && previous == controller.state;
    final canCancel = previous != null && !revoked && !checkAgain;
    final error = _error;
    final busy = _busy;
    return DesktopPairingLayout(
      child: CallbackShortcuts(
        bindings: {
          if (!busy)
            SingleActivator(
              LogicalKeyboardKey.keyV,
              meta: defaultTargetPlatform == TargetPlatform.macOS,
              control: defaultTargetPlatform == TargetPlatform.windows,
            ): () =>
                unawaited(_paste()),
          if (canCancel && !busy)
            const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pair with Hermes',
              style: ApolloTypography.heading(colors)
                  .copyWith(fontSize: 30, letterSpacing: -.85),
            ),
            if (revoked || canCancel) ...[
              const SizedBox(height: 16),
              Text(
                revoked
                    ? 'This computer is no longer paired. Enter a new code '
                          'to reconnect.'
                    : 'Pairing with a different Hermes will erase local '
                          'conversations on this computer.',
                style: body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Run this command on the computer where Hermes lives.',
              style: body,
            ),
            const SizedBox(height: 14),
            const _PairingCommand(),
            const SizedBox(height: 16),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(
                    text:
                        'Enter the full one-time code from the terminal, '
                        'starting with ',
                  ),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: ApolloInlineCodeChip(
                      '$pairingUriScheme://$pairingUriHost',
                    ),
                  ),
                  TextSpan(text: '. Keep it private.'),
                ],
              ),
              style: body,
            ),
            const SizedBox(height: 14),
            _codeField(colors, body, error),
            if (error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(error, style: body.copyWith(color: colors.alert)),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                textStyle: ApolloTypography.buttonLabel(colors.accentInk)
                    .copyWith(fontSize: 14),
              ),
              onPressed: busy ? null : _submit,
              child: Text(
                busy && !_erasing ? 'Pairing…' : 'Pair this computer',
              ),
            ),
            if (canCancel)
              TextButton(
                onPressed: busy ? null : _cancel,
                child: const Text('Cancel'),
              ),
            if (checkAgain)
              TextButton(
                onPressed: controller.retryAfterMismatch,
                child: const Text('Check again'),
              ),
            if (revoked)
              TextButton(
                onPressed: busy ? null : _erase,
                style: TextButton.styleFrom(foregroundColor: colors.alert),
                child: const Text('Erase conversations on this computer'),
              ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, color: colors.ink2, size: 16),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'End-to-end encrypted',
                    style: ApolloTypography.caption(colors)
                        .copyWith(color: colors.ink2),
                  ),
                ),
              ],
            ),
            const UpdatesEntry(),
            const SettingsLinks(),
          ],
        ),
      ),
    );
  }

  Widget _codeField(ApolloColors colors, TextStyle body, String? error) {
    const border = OutlineInputBorder(borderRadius: _fieldRadius);
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (!isHardwareEnter(event) || isComposing(_code.value)) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) unawaited(_submit());
        return KeyEventResult.handled;
      },
      child: TextFieldSemantics(
        action: IconButton(
          tooltip: defaultTargetPlatform == TargetPlatform.macOS
              ? 'Paste pairing code (⌘V)'
              : 'Paste pairing code (Ctrl+V)',
          onPressed: _busy ? null : _paste,
          icon: const Icon(Icons.content_paste_rounded, size: 18),
        ),
        child: TextField(
          key: _fieldKey,
          controller: _code,
          focusNode: _focus,
          autofocus: true,
          readOnly: _busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableInlinePrediction: false,
          enableIMEPersonalizedLearning: false,
          autofillHints: null,
          textInputAction: TextInputAction.done,
          style: body.copyWith(color: colors.ink),
          decoration: InputDecoration(
            hintText: 'Type or paste pairing code',
            hintStyle: body,
            fillColor: colors.raise,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 14,
            ),
            suffixIcon: const SizedBox.shrink(),
            enabledBorder: border.copyWith(
              borderSide: BorderSide(
                color: error == null ? colors.line2 : colors.alert,
              ),
            ),
            focusedBorder: border.copyWith(
              borderSide: BorderSide(
                color: error == null ? colors.accent : colors.alert,
                width: 1.5,
              ),
            ),
          ),
          onSubmitted: (_) => unawaited(_submit()),
          onChanged: (_) => _clearError(),
        ),
      ),
    );
  }
}

class const _PairingCommand() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(color: colors.sunk, borderRadius: _fieldRadius),
      child: Row(
        children: [
          Icon(Icons.terminal_rounded, color: colors.ink, size: 18),
          const SizedBox(width: 10),
          Flexible(
            child: SelectionArea(
              child: Text(
                _command,
                style: ApolloTypography.mono(colors)
                    .copyWith(color: colors.ink, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
