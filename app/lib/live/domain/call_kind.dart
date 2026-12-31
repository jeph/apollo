/// In [pilot], OpenAI's Skydive sees the screen, uses the device itself and
/// writes on the screen instead of speaking.
enum CallKind(
  final String label, {

  /// Whether the chat shows what is said in the call. For [pilot] it is left
  /// out on purpose: nobody can tell what the user says to Skydive, and what it
  /// writes makes little sense without that. The chat only gets what it asks
  /// Hermes, and the answers.
  required final bool isTranscribed,
}) {
  live('Live', isTranscribed: true),
  pilot('Pilot', isTranscribed: false),
}
