import 'package:markdown/markdown.dart' as md;

final _bareUrl = RegExp(r'^(https?://|www\.)', caseSensitive: false);
final _htmlTag = RegExp('</?[a-zA-Z][^>]*>');
final _lineEnd = RegExp(r'[\s,]*\n\s*');
final _spaces = RegExp('[ \t]+');

String spokenText(String markdown) {
  final speech = _SpokenText();
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parse(markdown);
  for (final node in nodes) {
    node.accept(speech);
  }
  return speech.text;
}

final class _SpokenText implements md.NodeVisitor {
  static const _silent = {'pre', 'img', 'sup', 'section'};
  static const _blocks = {
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'ul',
    'ol',
    'li',
    'pre',
    'blockquote',
    'table',
    'tr',
    'br',
  };

  final _buffer = StringBuffer();

  String get text => _buffer
      .toString()
      .replaceAll(_lineEnd, '\n')
      .replaceAll(_spaces, ' ')
      .trim();

  @override
  void visitText(md.Text text) =>
      _buffer.write(text.text.replaceAll(_htmlTag, ' '));

  @override
  bool visitElementBefore(md.Element element) {
    _breakLineAround(element);
    return !_silent.contains(element.tag) &&
        !(element.tag == 'a' && _bareUrl.hasMatch(element.textContent));
  }

  @override
  void visitElementAfter(md.Element element) {
    if (element.tag == 'th' || element.tag == 'td') _buffer.write(', ');
    _breakLineAround(element);
  }

  void _breakLineAround(md.Element element) {
    if (_blocks.contains(element.tag)) _buffer.writeln();
  }
}
