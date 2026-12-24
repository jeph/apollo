import 'package:apollo/live/domain/spoken_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Text read aloud', () {
    const cases = {
      'headings, emphasis and lists': (
        '# Trams\n\nTake **number 28** or _walk_.\n\n- `Graça`\n1. Alfama\n',
        'Trams\nTake number 28 or walk.\nGraça\nAlfama',
      ),
      'nested lists': (
        '1. **Eggs**\n   - Boil them\n     - Slowly\n   - Peel them\n2. Toast',
        'Eggs\nBoil them\nSlowly\nPeel them\nToast',
      ),
      'blocks inside a list': (
        '- Run\n  ```\n  x\n  ```\n  then stop\n- Note\n  > Careful',
        'Run\nthen stop\nNote\nCareful',
      ),
      'fenced code': (
        'Run this:\n\n```sh\nrm -rf /tmp/x\n```\n\nThen restart.',
        'Run this:\nThen restart.',
      ),
      'link addresses': (
        'See [the map](https://maps.test/a) or https://maps.test/b today.',
        'See the map or today.',
      ),
      'pictures and HTML line breaks': (
        'Here it is.\n\n![view](https://img.test/a.png)\n\nNice,<br>right?',
        'Here it is.\nNice, right?',
      ),
      'tables': (
        '| Stop | Time |\n| --- | --- |\n| Graça | 08:42 |',
        'Stop, Time\nGraça, 08:42',
      ),
      'emoji and non-Latin text': (
        '**今日は** 👩‍👩‍👧 *مرحبا* & 5 < 6',
        '今日は 👩‍👩‍👧 مرحبا & 5 < 6',
      ),
      'nothing but code': ('```\nx\n```', ''),
    };
    for (final MapEntry(key: name, value: (markdown, spoken))
        in cases.entries) {
      test('should be readable for $name', () {
        expect(spokenText(markdown), spoken);
      });
    }

    const mentioned = {
      'links by their name, but never an address': (
        'See [the map](https://maps.test/a), https://www.maps.test/b?x=1. Or '
            '`curl www.maps.test/c`, <https://maps.test/d>',
        'See the map, (link in the chat). Or curl (link in the chat), '
            '(link in the chat)',
      ),
      'code, tables and pictures by saying where they are': (
        'Run:\n\n```sh\nrm x\n```\n\n| A |\n| --- |\n| 1 |\n\n'
            '![view](https://img.test/a.png)\n\n```\ny\n```\n\nDone.',
        'Run:\nThere is code in the chat.\nThere is a table in the chat.\n'
            'There is a picture in the chat.\nDone.',
      ),
    };
    for (final MapEntry(key: name, value: (markdown, spoken))
        in mentioned.entries) {
      test('should mention $name', () {
        expect(spokenText(markdown, mentionsHidden: true), spoken);
      });
    }
  });
}
