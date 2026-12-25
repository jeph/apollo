/// `isCutOff` when the user interrupted the voice there.
typedef SaidLine = ({bool isUser, String text, bool isCutOff});

/// A fast model that decides whether the user has heard all of a result.
abstract interface class TellingJudge() {
  /// `said` is everything both have said since the voice got `text`. Null when
  /// nobody could decide.
  Future<bool?> wasTold(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  });
}
