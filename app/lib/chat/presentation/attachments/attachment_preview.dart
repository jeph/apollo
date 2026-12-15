import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class AttachmentPreview extends StatefulWidget {
  const new({
    required this.name,
    required this.mimeType,
    required this.load,
    required this.files,
    this.initialDownload,
    super.key,
  });

  final String name;
  final String mimeType;
  final Future<Uint8List> Function() load;
  final AttachmentFiles files;
  final Future<Uint8List>? initialDownload;

  @override
  State<AttachmentPreview> createState() => _AttachmentPreviewState();
}

class _AttachmentPreviewState extends State<AttachmentPreview> {
  late Future<Uint8List> _download = widget.initialDownload ?? widget.load();
  bool _saving = false;

  Future<void> _save(Uint8List bytes) async {
    if (_saving) return;
    setState(() => _saving = true);
    String? notice;
    try {
      final saved = await widget.files.save(
        name: widget.name,
        mimeType: widget.mimeType,
        bytes: bytes,
      );
      if (saved) notice = isDesktop ? 'Saved to Downloads' : 'File saved';
    } on Exception {
      notice = isDesktop
          ? 'Couldn’t save to Downloads. Check folder access and free space.'
          : 'Couldn’t save the file. Check storage or choose another location.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted && notice != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _download,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: Tooltip(
              message: widget.name,
              child: Text(widget.name, overflow: TextOverflow.ellipsis),
            ),
            actions: [
              if (bytes != null)
                IconButton(
                  tooltip: 'Save file',
                  onPressed: _saving ? null : () => _save(bytes),
                  icon: const Icon(Icons.file_download_outlined),
                ),
            ],
          ),
          body: SafeArea(
            child: switch (snapshot.connectionState) {
              ConnectionState.done when bytes != null => _FileContents(
                name: widget.name,
                mimeType: widget.mimeType,
                bytes: bytes,
              ),
              ConnectionState.done => _Notice(
                snapshot.error is ChatAttachmentUnavailableException
                    ? 'Hermes can no longer provide this file.'
                    : 'Couldn’t download this file. '
                          'Check your connection to Hermes.',
                onRetry: () {
                  final download = widget.load();
                  setState(() {
                    _download = download;
                  });
                },
              ),
              _ => const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading file',
                ),
              ),
            },
          ),
        );
      },
    );
  }
}

class _FileContents extends StatelessWidget {
  const new({required this.name, required this.mimeType, required this.bytes});

  final String name;
  final String mimeType;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    const unavailable = _Notice(
      'No preview available. Save the file to open it in another app.',
    );
    if (mimeType.startsWith('image/')) {
      return Center(
        child: InteractiveViewer(
          maxScale: 6,
          child: attachmentImage(bytes, onError: unavailable),
        ),
      );
    }
    final text =
        mimeType.startsWith('text/') ||
        mimeType == 'application/json' ||
        name.toLowerCase().endsWith('.md') ||
        name.toLowerCase().endsWith('.txt');
    if (!text) return unavailable;
    const limit = 64 * 1024;
    final truncated = bytes.length > limit;
    final content = utf8.decode(
      truncated ? Uint8List.sublistView(bytes, 0, limit) : bytes,
      allowMalformed: true,
    );
    final colors = context.apolloColors;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (truncated) ...[
            Text(
              'Preview truncated. Save the file to read it in full.',
              style: ApolloTypography.barTitle(colors),
            ),
            const SizedBox(height: 16),
          ],
          SelectableText(
            content,
            style: ApolloTypography.mono(colors)
                .copyWith(fontSize: 14, color: colors.ink),
          ),
        ],
      ),
    );
  }
}

enum AttachmentImageSize {
  thumbnail(160),
  inline(1024),
  full(2048);

  new(this.extent);

  final int extent;
}

Widget attachmentImage(
  Uint8List bytes, {
  required Widget onError,
  AttachmentImageSize size = AttachmentImageSize.full,
  Widget? loading,
}) {
  return Image(
    image: ResizeImage(
      MemoryImage(bytes),
      width: size.extent,
      height: size.extent,
      policy: ResizeImagePolicy.fit,
    ),
    fit: size == AttachmentImageSize.thumbnail ? BoxFit.cover : BoxFit.contain,
    frameBuilder: loading == null
        ? null
        : (_, child, frame, _) => frame == null ? loading : child,
    errorBuilder: (_, _, _) => onError,
  );
}

class _Notice extends StatelessWidget {
  const new(this.message, {this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Icon(
            Icons.description_outlined,
            color: context.apolloColors.accent,
            size: 40,
          ),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null)
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
