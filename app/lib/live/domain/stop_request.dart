/// What the voice hands over, word for word, to have Hermes stop.
const stopRequest = 'Stop everything';

final _outerPunctuation = RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true);
final _spaces = RegExp(r'\s+');

/// Only the exact words count, as "stop everything on my list" is work.
bool isStopRequest(String text) =>
    text
        .replaceAll(_outerPunctuation, '')
        .replaceAll(_spaces, ' ')
        .toLowerCase() ==
    stopRequest.toLowerCase();
