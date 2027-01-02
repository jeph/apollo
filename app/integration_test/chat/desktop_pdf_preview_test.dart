import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/data/native_attachment_files.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/presentation/attachments/attachment_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

final class _NoFiles implements AttachmentFiles {
  @override
  Future<List<OutgoingAttachment>> pick(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  ) => throw UnimplementedError();

  @override
  Future<List<OutgoingAttachment>?> paste(List<OutgoingAttachment> existing) =>
      throw UnimplementedError();

  @override
  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) => throw UnimplementedError();
}

final Uint8List threePageLetterPdf = base64Decode(
  'JVBERi0xLjQKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4K'
  'ZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFs0IDAgUiA2IDAgUiA4'
  'IDAgUl0gL0NvdW50IDMgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL0ZvbnQgL1N1'
  'YnR5cGUgL1R5cGUxIC9CYXNlRm9udCAvSGVsdmV0aWNhID4+CmVuZG9iago0IDAgb2Jq'
  'Cjw8IC9UeXBlIC9QYWdlIC9QYXJlbnQgMiAwIFIgL01lZGlhQm94IFswIDAgNjEyIDc5'
  'Ml0gL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgMyAwIFIgPj4gPj4gL0NvbnRlbnRz'
  'IDUgMCBSID4+CmVuZG9iago1IDAgb2JqCjw8IC9MZW5ndGggNDIgPj4Kc3RyZWFtCkJU'
  'IC9GMSA0OCBUZiA3MiA3MDAgVGQgKFBhZ2UgMSBvZiAzKSBUaiBFVAplbmRzdHJlYW0K'
  'ZW5kb2JqCjYgMCBvYmoKPDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFC'
  'b3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2VzIDw8IC9Gb250IDw8IC9GMSAzIDAgUiA+'
  'PiA+PiAvQ29udGVudHMgNyAwIFIgPj4KZW5kb2JqCjcgMCBvYmoKPDwgL0xlbmd0aCA0'
  'MiA+PgpzdHJlYW0KQlQgL0YxIDQ4IFRmIDcyIDcwMCBUZCAoUGFnZSAyIG9mIDMpIFRq'
  'IEVUCmVuZHN0cmVhbQplbmRvYmoKOCAwIG9iago8PCAvVHlwZSAvUGFnZSAvUGFyZW50'
  'IDIgMCBSIC9NZWRpYUJveCBbMCAwIDYxMiA3OTJdIC9SZXNvdXJjZXMgPDwgL0ZvbnQg'
  'PDwgL0YxIDMgMCBSID4+ID4+IC9Db250ZW50cyA5IDAgUiA+PgplbmRvYmoKOSAwIG9i'
  'ago8PCAvTGVuZ3RoIDQyID4+CnN0cmVhbQpCVCAvRjEgNDggVGYgNzIgNzAwIFRkIChQ'
  'YWdlIDMgb2YgMykgVGogRVQKZW5kc3RyZWFtCmVuZG9iagp4cmVmCjAgMTAKMDAwMDAw'
  'MDAwMCA2NTUzNSBmIAowMDAwMDAwMDA5IDAwMDAwIG4gCjAwMDAwMDAwNTggMDAwMDAg'
  'biAKMDAwMDAwMDEyNyAwMDAwMCBuIAowMDAwMDAwMTk3IDAwMDAwIG4gCjAwMDAwMDAz'
  'MjMgMDAwMDAgbiAKMDAwMDAwMDQxNSAwMDAwMCBuIAowMDAwMDAwNTQxIDAwMDAwIG4g'
  'CjAwMDAwMDA2MzMgMDAwMDAgbiAKMDAwMDAwMDc1OSAwMDAwMCBuIAp0cmFpbGVyCjw8'
  'IC9TaXplIDEwIC9Sb290IDEgMCBSID4+CnN0YXJ0eHJlZgo4NTEKJSVFT0YK',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Desktop PDF preview', () {
    final renderedPage = find.byWidgetPredicate(
      (widget) => widget is RawImage && widget.image != null,
    );

    Future<void> open(WidgetTester tester, Uint8List bytes) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: AttachmentPreview(
            name: 'report.pdf',
            mimeType: 'application/pdf',
            load: () async => bytes,
            files: _NoFiles(),
            openPdf: DesktopDownloads(() async => null).openPdf,
          ),
        ),
      );
    }

    Future<void> waitFor(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(finder, findsOneWidget);
    }

    testWidgets('should render each page of a real PDF at preview size', (
      tester,
    ) async {
      await open(tester, threePageLetterPdf);
      await waitFor(tester, find.text('1 / 3'));
      await waitFor(tester, renderedPage);

      await tester.tap(find.byTooltip('Next page'));
      await waitFor(tester, find.text('2 / 3'));
      await waitFor(tester, renderedPage);

      final page = tester.widget<RawImage>(renderedPage).image!;
      expect(page.height, pdfPreviewExtent);
      expect(page.width, closeTo(pdfPreviewExtent * 612 / 792, 1));
    });

    testWidgets('should explain that a damaged PDF has no preview', (
      tester,
    ) async {
      await open(tester, utf8.encode('%PDF-1.4\nnot really a PDF'));

      await waitFor(
        tester,
        find.text(
          'No preview available. Save the file to open it in another app.',
        ),
      );
      expect(renderedPage, findsNothing);
    });
  });
}
