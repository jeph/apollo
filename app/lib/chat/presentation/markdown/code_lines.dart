/// Some whole lines of a code block and their offset in it.
typedef CodeLines = ({int start, String text});

/// Lines of code are 20 px high, so this is as much as a progressive column
/// adds to a reply in one frame.
const codeLinesPerChunk = 12;

/// Splits [code] into chunks that look like one text when they are stacked. The
/// line breaks between the chunks aren't part of them.
List<CodeLines> splitCodeLines(String code) {
  final chunks = <CodeLines>[];
  for (
    var start = 0;
    ;
    start = chunks.last.start + chunks.last.text.length + 1
  ) {
    final end = _chunkEnd(code, start);
    chunks.add((start: start, text: code.substring(start, end)));
    if (end == code.length) return chunks;
  }
}

int _chunkEnd(String code, int start) {
  var end = start - 1;
  for (var line = 0; line < codeLinesPerChunk; line++) {
    end = code.indexOf('\n', end + 1);
    if (end == -1) return code.length;
  }
  // An empty text can't be selected, so a last empty line would be missing from
  // copied code if it was alone in its chunk.
  return end == code.length - 1 ? code.length : end;
}
