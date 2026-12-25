import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

class const AttachmentPreview({
  required final String name,
  required final String mimeType,
  required final Future<Uint8List> Function() load,
  required final AttachmentFiles files,
  required final OpenPdf openPdf,
  final Future<Uint8List>? initialDownload,
  super.key,
}) extends StatefulWidget {
  @override
  State<AttachmentPreview> createState() => _AttachmentPreviewState();
}

class const SaveAttachmentButton({
  required final String tooltip,
  required final Future<bool> Function() save,
  super.key,
}) extends StatefulWidget {
  @override
  State<SaveAttachmentButton> createState() => _SaveAttachmentButtonState();
}

class _SaveAttachmentButtonState() extends State<SaveAttachmentButton> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    String? notice;
    try {
      final saved = await widget.save();
      if (saved) notice = isDesktop ? 'Saved to Downloads' : 'Saved';
    } on AttachmentSaveDenied catch (error) {
      notice = error.photo
          ? 'Allow Apollo to save photos in Settings.'
          : 'Allow Apollo to save files in Settings.';
    } on ChatAttachmentUnavailableException {
      notice = 'Hermes can no longer provide this file.';
    } on Exception {
      notice = 'Couldn’t save the file. Check your connection and storage.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted && notice != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: widget.tooltip,
    onPressed: _saving ? null : _save,
    icon: _saving
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.file_download_outlined),
  );
}

class _AttachmentPreviewState() extends State<AttachmentPreview> {
  late Future<Uint8List> _download = widget.initialDownload ?? widget.load();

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
                SaveAttachmentButton(
                  tooltip: 'Save file',
                  save: () => widget.files.save(
                    name: widget.name,
                    mimeType: widget.mimeType,
                    bytes: bytes,
                  ),
                ),
            ],
          ),
          body: SafeArea(
            child: switch (snapshot.connectionState) {
              ConnectionState.done when bytes != null => _FileContents(
                name: widget.name,
                mimeType: widget.mimeType,
                bytes: bytes,
                openPdf: widget.openPdf,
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

class const _FileContents({
  required final String name,
  required final String mimeType,
  required final Uint8List bytes,
  required final OpenPdf openPdf,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const unavailable = _Notice(
      'No preview available. Save the file to open it in another app.',
    );
    if (mimeType == 'application/pdf') {
      return _PdfPreview(
        bytes: bytes,
        reader: openPdf,
        unavailable: unavailable,
      );
    }
    if (isImageAttachment(name, mimeType)) {
      return Center(
        child: InteractiveViewer(
          maxScale: 6,
          child: attachmentImage(
            bytes,
            name: name,
            mimeType: mimeType,
            onError: unavailable,
          ),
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

class const _PdfPreview({
  required final Uint8List bytes,
  required final OpenPdf reader,
  required final Widget unavailable,
}) extends StatefulWidget {
  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState() extends State<_PdfPreview> {
  int _index = 0;
  PdfDocument? _document;
  late Future<PdfPage?> _page = _open();
  Future<PdfPage?> _open() async {
    final document = await widget.reader(widget.bytes);
    if (!mounted) {
      await document.close();
      return null;
    }
    _document = document;
    return await document.page(0);
  }

  @override
  void dispose() {
    unawaited(_document?.close());
    super.dispose();
  }

  void _show(int index) {
    setState(() {
      _index = index;
      _page = _document!.page(index);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PdfPage?>(
    future: _page,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final page = snapshot.data;
      if (page == null) return widget.unavailable;
      return Column(
        children: [
          Expanded(
            child: Center(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image.memory(page.bytes, fit: BoxFit.contain),
              ),
            ),
          ),
          if (page.count > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _index > 0 ? () => _show(_index - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${_index + 1} / ${page.count}'),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: _index + 1 < page.count
                      ? () => _show(_index + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      );
    },
  );
}

enum AttachmentImageSize(final int extent) {
  thumbnail(160),
  inline(1024),
  full(2048),
}

Widget attachmentImage(
  Uint8List bytes, {
  required Widget onError,
  required String name,
  required String mimeType,
  AttachmentImageSize size = AttachmentImageSize.full,
  Widget? loading,
}) {
  if (_isSvg(name, mimeType)) {
    return SvgPicture.memory(
      bytes,
      fit: size == AttachmentImageSize.thumbnail
          ? BoxFit.cover
          : BoxFit.contain,
      placeholderBuilder: loading == null ? null : (_) => loading,
      errorBuilder: (_, _, _) => onError,
    );
  }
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

bool isImageAttachment(String name, String mimeType) =>
    mimeType.startsWith('image/') || _isSvg(name, mimeType);

bool _isSvg(String name, String mimeType) =>
    mimeType.toLowerCase() == 'image/svg+xml' ||
    name.toLowerCase().endsWith('.svg');

class const _Notice(final String message, {final VoidCallback? onRetry})
    extends StatelessWidget {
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
