/// What the user can read of a question. Kotlin has the same ones in the same
/// order.
enum QuestionView { whole, cutOff, nothing }

/// What Skydive wants to do. At the bottom unless that is where it happens.
typedef PilotQuestion = ({String title, bool isAtTop});

/// What Pilot shows over other apps.
abstract interface class PilotScreen() {
  /// Says on that display that Pilot is on, until [close]. Returns false if
  /// that isn't possible, because nobody could stop Pilot then.
  Future<bool> showBanner(String display, {required void Function() onStop});

  Future<QuestionView> showQuestion(PilotQuestion question);

  /// Whether Skydive may do it. False once the question is taken away.
  Future<bool> awaitAnswer();

  /// What happens if the user does nothing.
  void sayOnQuestion(String text);

  /// Takes the question away, if there is one. It is gone from the screen when
  /// this completes.
  Future<void> cancelConfirm();

  /// Skydive is about to change something on the screen.
  void castMagic();

  Future<void> close();
}
