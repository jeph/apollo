import 'dart:async';

import 'package:apollo/live/domain/telling_judge.dart';

typedef Judged = ({String text, bool isSummary, List<SaidLine> said});

final class FakeTellingJudge implements TellingJudge {
  FutureOr<bool?> verdict = false;
  final judged = <Judged>[];

  @override
  Future<bool?> wasTold(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  }) async {
    judged.add((text: text, isSummary: isSummary, said: said));
    return await verdict;
  }
}
