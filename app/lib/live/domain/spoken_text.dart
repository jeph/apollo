import 'package:markdown/markdown.dart' as md;

final _bareUrl = RegExp(r'^(https?://|www\.)', caseSensitive: false);
final _address = RegExp(
  r'''\b(?:https?://|www\.)[^\s<>]*[^\s<>.,;:!?)\]'"`]''',
  caseSensitive: false,
);
final _htmlTag = RegExp('</?[a-zA-Z][^>]*>');
final _lineEnd = RegExp(r'[\s,]*\n\s*');
final _spaces = RegExp('[ \t]+');

/// Leaves out what can't be read aloud. With [mentionsHidden] it says instead
/// that there is something to see in the chat.
String spokenText(String markdown, {bool mentionsHidden = false}) {
  final speech = _SpokenText(mentionsHidden: mentionsHidden);
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parse(markdown);
  for (final node in nodes) {
    node.accept(speech);
  }
  return speech.text;
}

/// With an address in its text, the Live voice makes things up.
String withoutAddresses(String text) =>
    text.replaceAll(_address, '(link in the chat)');

final class _SpokenText implements md.NodeVisitor {
  new({required this._mentionsHidden});

  static const _silent = {'pre', 'img', 'sup', 'section'};
  static const _mentions = {
    'pre': 'There is code in the chat.',
    'table': 'There is a table in the chat.',
    'img': 'There is a picture in the chat.',
  };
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

  final bool _mentionsHidden;
  final _mentioned = <String>{};
  final _buffer = StringBuffer();

  String get text => _buffer
      .toString()
      .replaceAll(_lineEnd, '\n')
      .replaceAll(_spaces, ' ')
      .trim();

  @override
  void visitText(md.Text text) {
    final words = text.text.replaceAll(_htmlTag, ' ');
    _buffer.write(_mentionsHidden ? withoutAddresses(words) : words);
  }

  @override
  bool visitElementBefore(md.Element element) {
    _breakLineAround(element);
    if (_mentionsHidden) return !_mention(element);
    return !_silent.contains(element.tag) &&
        !(element.tag == 'a' && _bareUrl.hasMatch(element.textContent));
  }

  bool _mention(md.Element element) {
    final mention = _mentions[element.tag];
    if (mention == null) return _silent.contains(element.tag);
    if (_mentioned.add(element.tag)) _buffer.writeln('\n$mention');
    return true;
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
