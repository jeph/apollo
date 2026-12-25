/// Remembers that the user knows where their voice goes in a Live call.
abstract interface class LiveIntroductionRepository() {
  Future<bool> wasAccepted();

  Future<void> accept();
}
