import 'dart:convert';

import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:flutter_test/flutter_test.dart';

const _request = 'Find a table for two';
const _table = 'Canto da Vila has a table for two at 8:15.';

String _sentence(int number) => 'Sentence number $number is about the trip.';

final String _trip = [for (var i = 0; i < 60; i++) _sentence(i)].join(' ');

Telling _telling(
  String text, {
  NewsKind kind = NewsKind.result,
  String? request = _request,
  TellingReason reason = TellingReason.isNew,
  bool isSummary = false,
}) => Telling(
  kind: kind,
  text: text,
  request: request,
  reason: reason,
  isSummary: isSummary,
);

void main() {
  group('Text to tell', () {
    test('should hold the request and the whole result', () {
      final text = textToTell(_telling(_table), maxBytes: usualTextBytes);

      expect(text, contains('"$_request"'));
      expect(text, endsWith(_table));
    });

    test('should ask differently for each kind and reason', () {
      final texts = {
        for (final kind in [
          NewsKind.result,
          NewsKind.question,
          NewsKind.unrequested,
          NewsKind.approval,
        ])
          textToTell(_telling('', kind: kind), maxBytes: usualTextBytes),
        for (final reason in TellingReason.values)
          textToTell(_telling('', reason: reason), maxBytes: usualTextBytes),
        textToTell(_telling('', isSummary: true), maxBytes: usualTextBytes),
      };

      expect(texts, hasLength(7));
    });

    test('should not name the request when it asks again', () {
      for (final reason in [
        TellingReason.wasSkipped,
        TellingReason.wasCutOff,
      ]) {
        final text = textToTell(
          _telling(_table, reason: reason),
          maxBytes: usualTextBytes,
        );

        expect(text, isNot(contains(_request)));
        expect(text, endsWith(_table));
      }
    });

    test('should leave out a request that is not known', () {
      final text = textToTell(
        _telling(_table, request: null),
        maxBytes: usualTextBytes,
      );

      expect(text, isNot(contains('"')));
    });

    test('should keep the beginning and the end of a long result', () {
      final telling = _telling(_trip, isSummary: true);

      final text = textToTell(telling, maxBytes: usualTextBytes);
      final rest = restOf(telling, maxBytes: usualTextBytes);

      expect(text, contains('questions: ${_sentence(0)} ${_sentence(1)}'));
      expect(text, contains('[…]'));
      expect(text, endsWith('${_sentence(58)} ${_sentence(59)}'));
      for (var i = 0; i < 60; i++) {
        expect(
          text.contains(_sentence(i)),
          isNot(rest.contains(_sentence(i))),
          reason: _sentence(i),
        );
      }
    });

    test('should say that the result is complete only when it is', () {
      const isComplete = 'You now have the full result.';
      String told(String result) => textToTell(
        _telling(result, isSummary: true),
        maxBytes: usualTextBytes,
      );

      expect(told(_trip), contains(isComplete));
      expect(told(_table), isNot(contains(isComplete)));
      expect(
        told(List.filled(5, _trip).join(' ')),
        isNot(contains(isComplete)),
      );
    });

    test('should keep both ends in the little room of a second try', () {
      final numbers = [for (var i = 0; i < 300; i++) '${i * 7919}.'].join(' ');
      for (final result in [numbers, _trip]) {
        final text = textToTell(
          _telling(result, request: 'x' * 200, isSummary: true),
          maxBytes: safeTextBytes,
        );

        final [beginning, end] = text.split(' […] ');
        expect(beginning, contains('questions: ${result.substring(0, 10)}'));
        expect(end, isNotEmpty);
        expect(result, endsWith(end));
      }
    });

    test('should ask a long question in full', () {
      final question = _telling(
        _table,
        kind: NewsKind.question,
        isSummary: true,
      );

      expect(
        textToTell(question, maxBytes: usualTextBytes),
        endsWith('Ask the user now: $_table'),
      );
    });

    test('should leave no rest when everything fits', () {
      expect(restOf(_telling(_table), maxBytes: usualTextBytes), isEmpty);
    });

    test('should never be longer than allowed', () {
      for (final kind in NewsKind.values) {
        for (final reason in TellingReason.values) {
          for (final isSummary in [true, false]) {
            for (final maxBytes in [usualTextBytes, safeTextBytes]) {
              final text = textToTell(
                _telling(
                  kind == NewsKind.approval ? '' : '山を見る。👩‍👩‍👧' * 500,
                  kind: kind,
                  request: '道をたずねる' * 100,
                  reason: reason,
                  isSummary: isSummary,
                ),
                maxBytes: maxBytes,
              );

              expect(utf8.encode(text).length, lessThanOrEqualTo(maxBytes));
            }
          }
        }
      }
    });
  });
}
