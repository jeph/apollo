import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/presentation/attachments/attachment_preview.dart';
import 'package:apollo/chat/presentation/attachments/attachment_scope.dart';
import 'package:apollo/chat/presentation/attachments/voice_memo.dart';
import 'package:material_ui/material_ui.dart';

class AttachmentCard extends StatelessWidget implements AttachmentMetadata {
  new remote(ChatAttachment file, {super.key})
    : name = file.name,
      mimeType = file.mimeType,
      size = file.sizeBytes,
      _remote = file,
      _bytes = null,
      onRemove = null;

  new local(OutgoingAttachment file, {this.onRemove, super.key})
    : name = file.name,
      mimeType = file.mimeType,
      size = file.bytes.length,
      _remote = null,
      _bytes = file.bytes;

  @override
  final String name;
  @override
  final String mimeType;
  final int size;
  static const int _autoPreviewLimit = 8 * 1024 * 1024;
  final ChatAttachment? _remote;
  final Uint8List? _bytes;
  final VoidCallback? onRemove;

  Widget voicePlayer(BuildContext context) {
    final scope = AttachmentScope.of(context);
    return VoiceMemo(
      key: ValueKey(_remote?.id ?? name),
      playback: scope.playback,
      load: () => _load(scope),
      onOpen: () => _open(context),
    );
  }

  Future<Uint8List> _load(AttachmentScope scope) async {
    final remote = _remote;
    return remote == null ? _bytes! : await scope.download(remote);
  }

  Future<void> _open(BuildContext context, {Future<Uint8List>? download}) {
    final scope = AttachmentScope.of(context);
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ScaffoldMessenger(
          child: AttachmentPreview(
            name: name,
            mimeType: mimeType,
            load: () => _load(scope),
            initialDownload: download,
            files: scope.files,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (onRemove != null ||
        !mimeType.startsWith('image/') ||
        size > _autoPreviewLimit) {
      return _fileCard(context);
    }
    final scope = AttachmentScope.of(context);
    return _InlineImage(
      key: ValueKey(_remote ?? _bytes!),
      card: this,
      load: () => _load(scope),
    );
  }

  Widget _fileCard(
    BuildContext context, {
    Widget? image,
    Future<Uint8List>? download,
  }) {
    final colors = context.apolloColors;
    final draft = onRemove != null;
    final description = _fileSize(size);
    void open() => _open(context, download: download);
    final footer = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            button: true,
            label: 'View $name, $description',
            child: ApolloInkWell(
              onTap: open,
              child: ExcludeSemantics(
                child: _details(
                  colors,
                  description,
                  draft: draft,
                  showIcon: image == null,
                ),
              ),
            ),
          ),
        ),
        if (draft)
          IconButton(
            tooltip: 'Remove $name',
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: onRemove,
          )
        else
          SaveAttachmentButton(
            key: ValueKey(_remote ?? _bytes!),
            tooltip: 'Download $name',
            save: () async {
              final scope = AttachmentScope.of(context);
              final bytes = await (download ?? _load(scope));
              return await scope.files.save(
                name: name,
                mimeType: mimeType,
                bytes: bytes,
              );
            },
          ),
      ],
    );
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: image == null ? 340 : 480),
        child: Material(
          color: colors.raise,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colors.line2),
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: image == null
              ? footer
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: ApolloInkWell(
                        onTap: open,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 360),
                          child: Center(heightFactor: 1, child: image),
                        ),
                      ),
                    ),
                    footer,
                  ],
                ),
        ),
      ),
    );
  }

  Widget _details(
    ApolloColors colors,
    String description, {
    required bool draft,
    required bool showIcon,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 8, draft ? 0 : 12, 8),
      child: Row(
        mainAxisSize: draft ? MainAxisSize.min : MainAxisSize.max,
        spacing: 10,
        children: [
          if (showIcon) _thumbnail(colors),
          Flexible(
            fit: draft ? FlexFit.loose : FlexFit.tight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: draft ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: ApolloTypography.barTitle(colors)
                      .copyWith(fontSize: 14),
                ),
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ApolloTypography.caption(colors)
                      .copyWith(color: colors.ink2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumbnail(ApolloColors colors) {
    final image = mimeType.startsWith('image/');
    final icon = Icon(
      image ? Icons.image_outlined : Icons.description_outlined,
      color: colors.accent,
    );
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: colors.wash,
        borderRadius: BorderRadius.circular(11),
      ),
      clipBehavior: Clip.antiAlias,
      child: image && _bytes != null
          ? attachmentImage(
              _bytes,
              size: AttachmentImageSize.thumbnail,
              onError: icon,
            )
          : icon,
    );
  }
}

class _InlineImage extends StatefulWidget {
  const new({required this.card, required this.load, super.key});

  final AttachmentCard card;
  final Future<Uint8List> Function() load;

  @override
  State<_InlineImage> createState() => _InlineImageState();
}

class _InlineImageState extends State<_InlineImage> {
  late final Future<Uint8List> _download = widget.load();

  static const _loading = AspectRatio(
    aspectRatio: 1.6,
    child: Center(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    return FutureBuilder<Uint8List>(
      future: _download,
      builder: (context, snapshot) {
        if (snapshot.hasError) return card._fileCard(context);
        final bytes = snapshot.data;
        final image = bytes == null
            ? _loading
            : attachmentImage(
                bytes,
                size: AttachmentImageSize.inline,
                loading: _loading,
                onError: const SizedBox.shrink(),
              );
        return card._fileCard(context, image: image, download: _download);
      },
    );
  }
}

String _fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
}
