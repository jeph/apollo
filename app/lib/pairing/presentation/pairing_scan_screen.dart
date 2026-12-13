import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/pairing/presentation/pairing_widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

typedef PairingScannerViewBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onCodeDetected,
);

class PairingScanScreen extends StatefulWidget {
  const new({
    required this.onClose,
    required this.onSubmitCode,
    this.inlineError,
    this.isPairing = false,
    this.scannerViewBuilder,
    super.key,
  });

  final VoidCallback onClose;
  final ValueChanged<String> onSubmitCode;
  final String? inlineError;
  final bool isPairing;
  final PairingScannerViewBuilder? scannerViewBuilder;

  @override
  State<PairingScanScreen> createState() => _PairingScanScreenState();
}

class _PairingScanScreenState extends State<PairingScanScreen> {
  String? _lastScannedValue;

  void _handleScannedCode(String rawValue) {
    if (widget.isPairing) {
      return;
    }
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty || trimmed == _lastScannedValue) {
      return;
    }
    _lastScannedValue = trimmed;
    widget.onSubmitCode(trimmed);
  }

  Future<void> _openPasteSheet() async {
    final submitted = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _PastePairingCodeSheet(),
    );
    if (!mounted || submitted == null) {
      return;
    }
    _lastScannedValue = null;
    widget.onSubmitCode(submitted);
  }

  @override
  Widget build(BuildContext context) {
    return PairingDarkSurface(
      child: Column(
        children: [
          PairingCameraTopBar(onClose: widget.onClose),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const SizedBox(height: 36),
                  _ScannerViewfinder(
                    isPairing: widget.isPairing,
                    scannerViewBuilder: widget.scannerViewBuilder,
                    onCodeDetected: _handleScannedCode,
                  ),
                  const SizedBox(height: 40),
                  _ScanStatusText(isPairing: widget.isPairing),
                  if (widget.inlineError != null) ...[
                    const SizedBox(height: 20),
                    _ScanInlineError(message: widget.inlineError!),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          _ScanPasteBar(
            disabled: widget.isPairing,
            onPressed: () => unawaited(_openPasteSheet()),
          ),
        ],
      ),
    );
  }
}

class _ScanStatusText extends StatelessWidget {
  const new({required this.isPairing});

  final bool isPairing;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Text(
            isPairing
                ? 'Connecting to Hermes...'
                : 'Point at the code Hermes is showing',
            textAlign: TextAlign.center,
            style: ApolloTypography.heading(colors)
                .copyWith(fontSize: 26, height: 32 / 26),
          ),
          const SizedBox(height: 12),
          Text(
            isPairing
                ? 'Completing encrypted handshake.'
                : 'The code works once.',
            textAlign: TextAlign.center,
            style: ApolloTypography.rowValue(colors),
          ),
        ],
      ),
    );
  }
}

class _ScanPasteBar extends StatelessWidget {
  const new({required this.disabled, required this.onPressed});

  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: ApolloButton(
        label: 'Paste pairing code',
        variant: ApolloButtonVariant.soft,
        icon: const Icon(Icons.content_paste),
        onPressed: disabled ? null : onPressed,
      ),
    );
  }
}

class _ScannerViewfinder extends StatelessWidget {
  const new({
    required this.isPairing,
    required this.onCodeDetected,
    this.scannerViewBuilder,
  });

  final bool isPairing;
  final ValueChanged<String> onCodeDetected;
  final PairingScannerViewBuilder? scannerViewBuilder;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;

    return SizedBox(
      width: 272,
      height: 272,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(18)),
                child: ColoredBox(
                  color: colors.sunk,
                  child: _buildCameraSurface(context),
                ),
              ),
            ),
          ),
          const _ViewfinderCorner(alignment: Alignment.topLeft),
          const _ViewfinderCorner(alignment: Alignment.topRight),
          const _ViewfinderCorner(alignment: Alignment.bottomLeft),
          const _ViewfinderCorner(alignment: Alignment.bottomRight),
          if (isPairing)
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pairingCameraBackground.withValues(alpha: 0.72),
                    borderRadius: const BorderRadius.all(Radius.circular(18)),
                  ),
                  child: Center(
                    child: CircularProgressIndicator(color: colors.accent),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCameraSurface(BuildContext context) {
    final builder = scannerViewBuilder;
    if (builder != null) {
      return builder(context, onCodeDetected);
    }
    return _LiveMobileScanner(onCodeDetected: onCodeDetected);
  }
}

class _LiveMobileScanner extends StatelessWidget {
  const new({required this.onCodeDetected});

  final ValueChanged<String> onCodeDetected;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;
    return MobileScanner(
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.isNotEmpty) {
            onCodeDetected(value);
            return;
          }
        }
      },
      errorBuilder: (context, error) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.videocam_off_outlined, size: 36, color: colors.ink2),
                const SizedBox(height: 10),
                Text(
                  'Camera unavailable.\nUse "Paste pairing code" below.',
                  textAlign: TextAlign.center,
                  style: ApolloTypography.caption(colors),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ViewfinderCorner extends StatelessWidget {
  const new({required this.alignment});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;
    const cornerRadius = Radius.circular(20);
    final stroke = BorderSide(color: colors.accent, width: 4);
    final isTop = alignment.y < 0;
    final isLeft = alignment.x < 0;

    return Align(
      alignment: alignment,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          border: Border(
            top: isTop ? stroke : BorderSide.none,
            bottom: !isTop ? stroke : BorderSide.none,
            left: isLeft ? stroke : BorderSide.none,
            right: !isLeft ? stroke : BorderSide.none,
          ),
          borderRadius: BorderRadius.only(
            topLeft: isTop && isLeft ? cornerRadius : Radius.zero,
            topRight: isTop && !isLeft ? cornerRadius : Radius.zero,
            bottomLeft: !isTop && isLeft ? cornerRadius : Radius.zero,
            bottomRight: !isTop && !isLeft ? cornerRadius : Radius.zero,
          ),
        ),
      ),
    );
  }
}

class _ScanInlineError extends StatelessWidget {
  const new({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    const colors = ApolloColors.mocha;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.alert.withValues(alpha: 0.14),
        borderRadius: ApolloRadii.cardBorder,
        border: Border.all(color: colors.alert.withValues(alpha: 0.4)),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: ApolloTypography.body(colors)
            .copyWith(fontSize: 14, color: colors.alert),
      ),
    );
  }
}

class _PastePairingCodeSheet extends StatefulWidget {
  const new();

  @override
  State<_PastePairingCodeSheet> createState() => _PastePairingCodeSheetState();
}

class _PastePairingCodeSheetState extends State<_PastePairingCodeSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (!mounted || text == null || text.isEmpty) {
      return;
    }
    _controller.text = text;
    setState(() {});
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: colors.raise,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(ApolloRadii.dialog),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Paste pairing code', style: ApolloTypography.title(colors)),
              const SizedBox(height: 6),
              Text(
                'Copy the apollo://pair code printed by hermes apollo pair.',
                style: ApolloTypography.rowValue(colors),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                textAlignVertical: TextAlignVertical.center,
                style: ApolloTypography.mono(colors),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.all(16),
                  hintStyle: ApolloTypography.mono(colors)
                      .copyWith(color: colors.ink3),
                  hintText: 'apollo://pair?v=2&relay=...',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              ApolloButton(
                label: 'Pair with Hermes',
                onPressed: _controller.text.trim().isEmpty ? null : _submit,
              ),
              const SizedBox(height: 6),
              ApolloButton(
                label: 'Paste from clipboard',
                variant: ApolloButtonVariant.quiet,
                onPressed: () => unawaited(_pasteFromClipboard()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
