/// Finds the user's keys among all that macOS counted. It can count Apollo's own ones late, which
/// makes the user's look like fewer for a while.
struct UserKeyCount {
  private var before: Int?

  /// `own` is how many of the `counted` keys came from Apollo, and `isSettled` is whether macOS has
  /// counted all of those by now.
  mutating func hasGrown(counted: Int, own: Int, isSettled: Bool) -> Bool {
    let now = counted - own
    let before = before ?? now
    self.before = isSettled ? now : max(before, now)
    return now > before
  }
}
