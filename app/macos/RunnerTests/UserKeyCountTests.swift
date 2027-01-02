import Testing

struct UserKeyCountTests {
  @Test("should not take Apollo's own keys for the user's, even if macOS counts them late")
  func ownKeys() {
    var keys = UserKeyCount()

    let seen = [(100, 0, true), (100, 8, false), (103, 8, false), (108, 8, false), (108, 8, true)]
      .map { keys.hasGrown(counted: $0, own: $1, isSettled: $2) }

    #expect(!seen.contains(true))
  }

  @Test("should notice the user's key between Apollo's own")
  func userWhileApolloTypes() {
    var keys = UserKeyCount()

    let seen = [(100, 0, true), (102, 4, false), (105, 4, false), (105, 4, false)]
      .map { keys.hasGrown(counted: $0, own: $1, isSettled: $2) }

    #expect(seen == [false, false, true, false])
  }

  @Test("should notice the user again after macOS left out some of Apollo's keys")
  func lostKeys() {
    var keys = UserKeyCount()

    let seen = [(100, 0, true), (100, 5, false), (100, 5, true), (101, 5, true)]
      .map { keys.hasGrown(counted: $0, own: $1, isSettled: $2) }

    #expect(seen == [false, false, false, true])
  }
}
