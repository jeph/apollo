/// In [pilot], OpenAI's Skydive sees the screen, uses the device itself and
/// writes on the screen instead of speaking.
enum CallKind(final String label) {
  live('Live'),
  pilot('Pilot'),
}
