---
name: testing-best-practices
description: Use whenever writing unit tests or testing in general.
---

# Testing Best Practices

Distilled from Google Testing Blog's *Testing on the Toilet* (TotT) series (`testing.googleblog.com`), stripped of Google-internal infrastructure and single-framework trivia, and adapted with Apollo's preference for Arrange–Act–Assert whole-object (broad) equality assertions (drawn from Gerard Meszaros's *Expected Object*, Mark Seemann's *Structural Equality*, and `matklad`'s data-driven testing guidance).

**Precedence:** Repository `AGENTS.md` rules always take precedence where they specify project conventions:
- **Living documentation & naming:** Group by subject and use behavioral sentence-style names (`"should ..."`):
  - Dart (`flutter_test`): `group('<subject>', ...)` + `test('should ...', ...)`
  - Python (`pytest`): grouped by subject + `test_should_...`
  - Rust (`#[test]`): `mod <subject>` + `should_...`
- **Hexagonal Architecture & DI:** Inject ports/fakes at boundaries rather than reaching into globals or mocking external SDKs.
- **Broad whole-object equality:** Prefer Arrange–Act–Assert tests that construct the full expected value and assert structural equality (`actual == expected`) over cherry-picking individual fields.
- **No comments by default** and **never suppress lint/type-checker rules** as an escape hatch.

---

## 1. Core Qualities & Test Strategy

### Fidelity, Resilience, and Precision
Every test balances three qualities:
- **Fidelity:** Fails when the code under test is broken. Maximize by covering real code paths and asserting relevant expected state.
- **Resilience:** Does not fail when the code under test is refactored without changing behavior. Maximize by testing public APIs, favoring real implementations/fakes over mocks, and eliminating flakiness.
- **Precision:** Tells you immediately *where* and *why* a defect occurred. Maximize by keeping tests small, focused, and descriptively named.

### What Makes a Good Test: Clarity, Completeness, Conciseness, Resilience
A good test serves as readable documentation of the public API. It is **complete** (contains everything needed to understand it) and **concise** (contains no distracting noise).

Bad (noisy constructor, hidden inputs, brittle when constructor changes):
```java
void shouldPerformAddition() {
  Calculator calculator = new Calculator(new RoundingStrategy(),
      "unused", ENABLE_COSINE_FEATURE, 0.01, calculusEngine, false);
  int result = calculator.doComputation(makeTestComputation());
  assertEquals(5, result); // Where did 5 come from?
}
```

Good (irrelevant setup hidden in helper, relevant inputs explicit):
```java
void shouldPerformAddition() {
  Calculator calculator = newCalculator();
  int result = calculator.doComputation(makeAdditionComputation(2, 3));
  assertEquals(5, result);
}
```

### SMURF: Beyond the Test Pyramid
The test pyramid (many unit tests, fewer integration tests, fewest E2E tests) is a starting heuristic. Balance your suite across five **SMURF** dimensions:
- **S**peed — faster tests run more often and catch defects sooner.
- **M**aintainability — larger scopes suffer more dependency churn and requirement drift.
- **U**tilization — keep CPU/memory/disk usage low so cost scales linearly.
- **R**eliability — unreliable/flaky tests waste time and erode trust; non-determinism grows with scope.
- **F**idelity — closer approximation of production conditions (real storage, concurrency, wire formats) catches integration bugs unit tests miss.

Improve any dimension whenever you can do so without harming the others.

### Risk-Driven Testing
Tests are a means to reduce key project risks, not a ritual checkbox. Before writing a suite, identify the highest risks (data corruption, crashes, subtle edge cases, short-lived migrations) and choose the cheapest verification that mitigates them—whether unit tests, integration tests, fuzzing, or targeted manual checks for throwaway one-off flows.

### The Way of TDD (Red–Green–Refactor)
When using Test-Driven Development, work in tight cycles:
1. **Red:** Write a failing test for the next behavior.
2. **Green:** Write just enough production code to make it pass.
3. **Refactor:** Simplify and clean up production code while keeping tests green.

Example — adding an `ABSTAIN` vote option to an existing voting function:
```python
# 1. Red: write a failing test first
def test_should_ignore_abstain_votes():
    assert outcome([Vote.FOR, Vote.FOR, Vote.AGAINST, Vote.ABSTAIN]) == "Approved"

# 2. Green: make it pass with the smallest change
def outcome(ballots):
    if ballots.count(Vote.FOR) > (len(ballots) - ballots.count(Vote.ABSTAIN)) / 2:
        return "Approved"
    return "Rejected"

# 3. Refactor: simplify while tests stay green
def outcome(ballots):
    counts = Counter(ballots)
    return "Approved" if counts[Vote.FOR] > counts[Vote.AGAINST] else "Rejected"
```

### What Makes a Good End-to-End Test
End-to-end tests are slower, flakier, and costlier to maintain than unit or integration tests. Use them sparingly for properties smaller tests cannot verify (cross-system wiring, resource allocation, concurrency, API compatibility):
- Keep the total count low: roughly one E2E test per critical user journey and critical error class.
- Assert overall user-visible behavior, not fragile exact copy or pixel layouts.
- Keep test data ephemeral and hermetic so runs do not pollute each other.
- Make failures debuggable by capturing overview logs and relevant state snapshots on failure.

---

## 2. Test Behavior & Public APIs, Not Implementation

### Test Behavior, Not Implementation
Tests should verify *what* the public API does, not *how* it does it internally. Refactoring an implementation without changing observable behavior should require zero assertion changes.

```java
// Initial implementation:
class Calculator {
  int add(int a, int b) { return a + b; }
}

// Behavior-focused test:
void shouldAddIntegers() {
  assertEquals(3, calculator.add(2, 1));
  assertEquals(2, calculator.add(2, 0));
  assertEquals(1, calculator.add(2, -1));
}

// Refactored implementation using a collaborator:
class Calculator {
  private final AdderFactory adderFactory;
  int add(int a, int b) {
    Adder adder = adderFactory.createAdder();
    return adder.compute(new Number(a), new Number(b)).toInt();
  }
}
```
The existing `shouldAddIntegers` test continues to pass unchanged (only constructor wiring in the test helper may need updating).

### Prefer Testing Public APIs Over Implementation-Detail Classes
An implementation-detail class exists solely to support a public API and has one or very few internal callers—treat it like a private method.

```java
class UserInfoValidator {
  void validate(UserInfo info) {
    if (info.getDateOfBirth().isInFuture()) {
      throw new ValidationException();
    }
  }
}

public class UserInfoService {
  private final UserInfoValidator validator;
  public void save(UserInfo info) {
    validator.validate(info);
    writeToDatabase(info);
  }
}
```
Prefer testing `UserInfoValidator` indirectly through `UserInfoService.save(...)` rather than writing dedicated tests for the internal helper. Restrict visibility of implementation-detail classes. Only test an internal helper directly when it is genuinely complex or testing all its edge cases through the public API would be impractical.

### Change-Detector Tests Considered Harmful
A **change-detector test** mirrors the exact structure of the production code (typically via strict mock call verification) and breaks on any harmless refactor without verifying correctness.

Bad (change-detector test — breaks on any refactor, verifies no actual work):
```python
# Production code:
def process(work):
    first_part.process(work)
    second_part.process(work)

# Test code:
part1 = mock(FirstPart)
part2 = mock(SecondPart)
work = Work()
Processor(part1, part2).process(work)
verify_in_order(
    part1.process(work),
    part2.process(work),
)
```
Change-detector tests have negative value: they catch no bugs and slow down every refactor. Rewrite them to assert observable outcomes, or delete them.

### Test Behaviors, Not Methods
Do not force a 1:1 mapping between production methods and test functions. One method often exhibits multiple behaviors, and one behavior may span multiple methods.

Bad (one test checking every behavior of `processTransaction`):
```java
void testProcessTransaction() {
  User user = newUserWithBalance(LOW_BALANCE_THRESHOLD.plus(dollars(2)));
  transactionProcessor.processTransaction(
      user, new Transaction("Widget", dollars(3)));
  assertContains("You bought a Widget", ui.getText());
  assertEquals(1, user.getEmails().size());
  assertEquals("Your balance is low", user.getEmails().get(0).getSubject());
}
```

Good (separate test per behavior):
```java
void shouldDisplayPurchaseNotification() {
  transactionProcessor.processTransaction(
      new User(), new Transaction("Widget"));
  assertContains("You bought a Widget", ui.getText());
}

void shouldSendEmailWhenBalanceDropsBelowThreshold() {
  User user = newUserWithBalance(LOW_BALANCE_THRESHOLD.plus(dollars(2)));
  transactionProcessor.processTransaction(user, new Transaction(dollars(3)));
  assertEquals(1, user.getEmails().size());
  assertEquals("Your balance is low", user.getEmails().get(0).getSubject());
}
```

### Testing UI Logic? Follow the User ("Use the Front Door First")
For UI components, interact through the rendered UI elements (buttons, inputs, visible text) rather than invoking internal event handlers directly.

Bad (bypasses the UI — misses that `<button disabled>` cannot be clicked):
```typescript
it('should submit purchase request', () => {
  const controller = new PurchasePage();
  controller.handleBuyClick(data);
  expect(service).toHaveBeenCalledWith(expectedData);
});
```

Good (drives the rendered component as a user would, catching disabled/hidden controls):
```typescript
it('should submit purchase request', () => {
  render(PurchasePage);
  buttonWithText('Buy').click();
  expect(service).toHaveBeenCalledWith(expectedData);
});
```
Component-level UI tests run fast in a self-contained environment without a backend while treating the UI as the public API.

---

## 3. Test Structure, Clarity & Readability

### Writing Descriptive Test Names
A test name must state both **the scenario** and **the expected outcome**, so readers know what is broken from the test name alone without reading the test body.

Bad (names the scenario, hides the expected outcome):
```java
void isUserLockedOut_invalidLogin() {
  authenticator.authenticate(username, invalidPassword);
  assertFalse(authenticator.isUserLockedOut(username));
  authenticator.authenticate(username, invalidPassword);
  assertFalse(authenticator.isUserLockedOut(username));
  authenticator.authenticate(username, invalidPassword);
  assertTrue(authenticator.isUserLockedOut(username));
}
```

Good (scenario + expected outcome, using `AGENTS.md` `"should ..."` style):
```java
void shouldLockOutUserAfterThreeInvalidLoginAttempts() { ... }
```
Reading the list of test names for a subject should read like a complete specification of its behaviors.

### Keep Tests Focused
Test one scenario per test function. A common smell of testing multiple scenarios is asserting the output of one call and then making another call to the system under test.

Bad (three scenarios chained in one test):
```cpp
void withdrawFromAccount() {
  auto tx = account.deposit(usd(5));
  clock.advance(MIN_TIME_TO_SETTLE);
  account.settle(tx);

  assertOk(account.withdraw(usd(5)));
  assertRejected(account.withdraw(usd(1)));
  account.setOverdraftLimit(usd(1));
  assertOk(account.withdraw(usd(1)));
}
```

Good (one scenario per test, shared setup in a small helper):
```cpp
void shouldAllowWithdrawalWithinBalance() {
  depositAndSettle(usd(5));
  assertOk(account.withdraw(usd(5)));
}

void shouldRejectWithdrawalExceedingBalance() {
  depositAndSettle(usd(5));
  assertRejected(account.withdraw(usd(6)));
}

void shouldAllowOverdraftUpToConfiguredLimit() {
  depositAndSettle(usd(5));
  account.setOverdraftLimit(usd(1));
  assertOk(account.withdraw(usd(6)));
}
```

### Keep Cause and Effect Clear
Place the setup (cause) immediately next to the assertion (effect). Do not mutate test-specific inputs in a distant shared `setUp` fixture.

Bad (cause is hidden 200 lines away in `setUp`):
```java
private final Tally tally = new Tally();

void setUp() {
  tally.increment("key1", 8);
  tally.increment("key2", 100);
  tally.increment("key1", 0);
  tally.increment("key1", 1);
}

// 200 lines later...
void shouldIncrementExistingKey() {
  assertEquals(9, tally.get("key1"));
}
```

Good (each test states its own cause and effect inline):
```java
private final Tally tally = new Tally();

void shouldIncrementNewKey() {
  tally.increment("key", 100);
  assertEquals(100, tally.get("key"));
}

void shouldIncrementExistingKey() {
  tally.increment("key", 8);
  tally.increment("key", 1);
  assertEquals(9, tally.get("key"));
}

void shouldNotChangeCountWhenIncrementedByZero() {
  tally.increment("key", 8);
  tally.increment("key", 0);
  assertEquals(8, tally.get("key"));
}
```

### Include Only Relevant Details in Tests
Keep relevant values visible in the test body so data flow is obvious, and push irrelevant construction noise into helpers.

Bad (too much noise):
```python
def test_should_return_account_balance():
    settings = BankSettings(FDIC_INSURED, REGULATED, US_BASED)
    account = Account(settings, ID, BALANCE, ADDRESS, NAME, EMAIL, PHONE)
    assert account.get_balance() == BALANCE
```

Also bad (relevant detail hidden in helper):
```python
def test_should_return_account_balance():
    account = _create_account()
    assert account.get_balance() == BALANCE
```

Good (noise hidden, relevant parameter explicit):
```python
def test_should_return_account_balance():
    account = _create_account(balance=BALANCE)
    assert account.get_balance() == BALANCE
```

Similarly, keep the data flow visible across setup, act, and assert:

Bad (flow of data hidden inside helpers):
```python
def test_should_reject_overdraw():
    account = _create_account()
    outcome = _overdraw(account)
    _assert_withdraw_failed(outcome, account)
```

Good (flow of data clear in the test body):
```python
def test_should_reject_overdraw():
    account = _create_account(balance=100)
    outcome = _withdraw(account, amount=101)
    assert outcome == Outcome.FAILED
    assert account.get_balance() == 100
```

### Tests Too DRY? Make Them DAMP!
Production code favors **DRY** (*Don't Repeat Yourself*). Tests have no tests of their own, so they should favor **DAMP** (*Descriptive and Meaningful Phrases*): prioritize obvious readability over eliminating every repetition.

Bad (too DRY — requires jumping between `setUp`, helper, and loop):
```python
def setUp(self):
    self.users = [User("alice"), User("bob")]
    self.forum = Forum()

def test_should_register_multiple_users(self):
    self._register_all_users()
    for user in self.users:
        assert self.forum.has_registered_user(user)

def _register_all_users(self):
    for user in self.users:
        self.forum.register(user)
```

Good (DAMP — self-contained and immediately verifiable by inspection):
```python
def test_should_register_multiple_users():
    forum = Forum()
    user1 = User("alice")
    user2 = User("bob")

    forum.register(user1)
    forum.register(user2)

    assert forum.has_registered_user(user1)
    assert forum.has_registered_user(user2)
```
Use helpers to hide irrelevant boilerplate (like constructing value objects), not to hide the test's core actions or assertions.

### Don't Put Logic in Tests
Production code computes outputs from arbitrary inputs; tests state concrete input/output pairs directly. Loops, conditionals, and string concatenation in tests hide bugs in the test itself.

Bad (string concatenation hides a double-slash bug):
```java
void shouldNavigateToPhotosPage() {
  String baseUrl = "https://example.com/";
  Navigator nav = new Navigator(baseUrl);
  nav.goToPhotosPage();
  assertEquals(baseUrl + "/u/0/photos", nav.getCurrentUrl());
}
```

Good (inlining the literal immediately exposes the bug):
```java
void shouldNavigateToPhotosPage() {
  Navigator nav = new Navigator("https://example.com/");
  nav.goToPhotosPage();
  assertEquals("https://example.com/u/0/photos", nav.getCurrentUrl());
}
```
If a test genuinely needs nontrivial helper logic, extract it into a dedicated test utility and test that utility itself.

### Cleanly Create Test Data (Test Data Builders)
Avoid telescoping helper parameter lists or exploding `newCompanyWithXAndY(...)` helper variants. Use a **Test Data Builder** (or keyword defaults in Python/Dart, struct-update/builder in Rust) that initializes required fields to valid defaults and lets each test override only what matters.

Bad (telescoping parameters or combinatorial helper explosion):
```java
Company small = newCompany(2, 2, null, PUBLIC);
Company privatelyOwned = newCompany(null, null, null, PRIVATE);
Company bankrupt = newCompany(null, null, PAST_DATE, PUBLIC);
```

Good (builder or keyword-arg factory with safe defaults):
```java
Company small = newCompany().setEmployees(2).setBoardMembers(2).build();
Company privatelyOwned = newCompany().setType(PRIVATE).build();
Company bankrupt = newCompany().setBankruptcyDate(PAST_DATE).build();
Company arbitraryCompany = newCompany().build();

private static Company.Builder newCompany() {
  return Company.newBuilder().setType(PUBLIC).setEmployees(100);
}
```
**Important:** Never rely implicitly on a helper's default value when that value matters to the test's assertion—set it explicitly so readers never have to inspect the helper:
```java
Company publicNoBoardMembers =
    newCompany().setType(PUBLIC).clearBoardMembers().build();
```

---

## 4. Assertions, Values & Actionable Failures

### Test Failures Should Be Actionable
When a test fails, the test name and failure output alone should give enough information to start debugging—without adding print statements and rerunning.

Bad (boolean check discards the error detail):
```cpp
// Failure: Expected true, Actual false
assertTrue(loadMetadata().isOk());
```

Good (precise assertion prints the actual error):
```cpp
// Failure: Expected OK, Actual NOT_FOUND: /path/to/metadata.bin
assertOk(loadMetadata());
```
Use the most specific assertion/matcher your test framework offers (`assertEqual`, error-type/message matchers, collection matchers) instead of reducing rich values to booleans.

### Prefer Arrange–Act–Assert with Whole-Object (Broad) Equality Assertions
Structure unit tests cleanly into **Arrange–Act–Assert (AAA)**: define the inputs and the complete **Expected Object** during setup, execute the behavior under test in one clear step, and assert full structural equality (`actual == expected`) against the whole returned value or state.

Why broad whole-object equality beats field-by-field narrow assertions:
- **Higher fidelity & zero silent side effects:** Comparing the entire object verifies both that the expected change occurred *and* that sibling fields were not accidentally cleared, overwritten, or mutated.
- **Catches new properties automatically:** When a new field is added to a domain type or boundary DTO (`DB ↔ Domain ↔ Wire`), existing tests fail immediately (or fail to compile on exhaustive constructors/struct literals), forcing every test to account for the new property instead of silently ignoring it.
- **Simpler, less mental overhead:** One `actual == expected` assertion replaces noisy sequences of property checks, eliminates custom assertion logic, and avoids "primitive obsession" in assertions (exposing internal getters solely so tests can poke at individual fields).
- **Concrete executable documentation:** Writing out the full expected value states the exact contract of the operation without duplicating production formulas inside the test.

Bad (cherry-picks fields, misses unintended mutations on sibling fields, and stays green when a new field is mapped wrong):
```python
def test_should_add_discounted_line_item() -> None:
    invoice = Invoice(customer_id="cust-1", discount_percent=30)
    product = Product(id="prod-88", name="Widget", unit_price_cents=1999)

    updated = invoice.add_item(product, quantity=5)

    assert len(updated.items) == 1
    assert updated.items[0].quantity == 5
    assert updated.items[0].extended_price_cents == 6996
```

Good (Arrange inputs + complete expected object, single Act line, single whole-object Assert):
```python
def test_should_add_discounted_line_item() -> None:
    invoice = Invoice(customer_id="cust-1", discount_percent=30, items=())
    product = Product(id="prod-88", name="Widget", unit_price_cents=1999)
    expected = Invoice(
        customer_id="cust-1",
        discount_percent=30,
        items=(
            LineItem(
                product_id="prod-88",
                quantity=5,
                unit_price_cents=1999,
                discount_percent=30,
                extended_price_cents=6996,
            ),
        ),
    )

    actual = invoice.add_item(product, quantity=5)

    assert actual == expected
```

When a test transforms an existing object and only one or two fields change, derive `expected` from the input baseline via an immutable copy (`dataclasses.replace`, Rust struct update `..baseline`, Dart `copyWith`) so the diff stands out clearly *while still asserting equality on every field*:

Good (Rust — explicit delta, full structural equality via `#[derive(Debug, PartialEq, Eq)]`):
```rust
#[test]
fn should_rename_conversation() {
    let initial = Conversation {
        id: ConversationId::from("conv-1"),
        title: "Old title".into(),
        unread_count: 2,
        updated_at_ms: 1_700_000_000_000,
    };
    let expected = Conversation {
        title: "New title".into(),
        ..initial.clone()
    };

    let actual = initial.rename("New title");

    assert_eq!(actual, expected);
}
```

Good (Dart — Arrange inputs + expected value object, single Act, single whole-object Assert):
```dart
test('should strip trailing Controller suffix from route', () {
  const builder = UrlBuilder();
  final expected = builder.withController('Reservations');

  final actual = builder.withController('ReservationsController');

  expect(actual, expected);
});
```

Guidelines for making whole-object equality work smoothly:
- **Design value types for structural equality:** Use `#[derive(Debug, PartialEq, Eq)]` in Rust, `@dataclass(frozen=True)` in Python, and structural-equality value classes (with deep collection equality) in Dart so `actual == expected` compares every field automatically.
- **Keep non-deterministic fields deterministic via DI:** Inject fake clocks, RNGs, and ID generators so timestamps, nonces, and IDs have exact known values in `expected` rather than falling back to partial assertions.
- **Keep domain types cohesive:** If constructing an `expected` object feels painfully bloated across many tests, treat it as design feedback that the type may be doing too much and should be split.
- **Last-resort exception for extremely large or complex objects:** Only when an object is genuinely massive or prohibitively complex to construct in full (for example, a huge external/generated schema like a large Protobuf message that you cannot split or simplify via a baseline copy) may you fall back to asserting the relevant subset of fields—keep at least one full-object test for the core mapping/serialization path, and treat partial assertions strictly as a last resort rather than a convenience shortcut.
- **Narrow exceptions when the contract leaves a detail unspecified:** Fall back to narrower or unordered assertions for genuinely unspecified aspects (such as hash-set iteration order or opaque third-party error wording).

### Expressive Test APIs Prevent Brittleness
Brittle tests often happen when a test asserts an incidental detail (like hash-set iteration order or exact serialized formatting) instead of the actual invariant.

Bad (depends on arbitrary hash iteration order):
```cpp
// Fails whenever hash seed or container implementation changes
assertElementsInOrder(getValuesFromConfig(defaultConfig), {29, 17, 31});
```

Good (expresses the true invariant — unordered membership):
```cpp
assertUnorderedElements(getValuesFromConfig(defaultConfig), {17, 29, 31});
```
Prefer domain-level matchers (e.g., `isSquare(shape)` over exact serialized JSON, or unordered collection assertions over ordered ones) when exact ordering or representation is not part of the contract.

### Choosing Values for Robust Tests
Default values can mask bugs and produce false-green tests.

Bad (buggy `insert` ignores `value` and default-initializes to `0`, yet the test passes):
```cpp
void MyMap::insert(int key, int value) {
  internal_map_[key]; // Bug: never assigns value
}

void shouldInsertValue() {
  MyMap map;
  map.insert(1, 0);
  assertEquals(0, map.get(1)); // False pass!
}
```

Good (non-default values, and distinct values for each parameter so swapped arguments cannot pass):
```cpp
void shouldInsertValue() {
  MyMap map;
  map.insert(/*key=*/1, /*value=*/2);
  assertEquals(2, map.get(1));
}
```
Guidelines for test inputs:
- **Use non-default values** (non-zero numbers, non-empty strings, non-first enum variants) to prove the code actually uses the input.
- **Use distinct values for different parameters** to catch swapped arguments or accidental reuse.
- **Cover boundaries and edge cases** (empty/null/missing inputs, numeric limits, special branches) and use parameterized tests or fuzzing when covering a broad input domain.

---

## 5. Test Doubles: Real > Fake > Stub/Mock

### Know Your Test Doubles
- **Stub:** No logic; returns canned values to drive the system under test into a desired state.
- **Mock:** Records calls and fails the test if expected interactions do not happen.
- **Fake:** A lightweight working implementation of an API (e.g., an in-memory repository) that behaves like the real one without production infrastructure.

```java
// Stub — canned return values
AccessManager manager = new AccessManager(stubAuthService);
when(stubAuthService.isAuthenticated(USER_ID)).thenReturn(false);
assertFalse(manager.userHasAccess(USER_ID));
when(stubAuthService.isAuthenticated(USER_ID)).thenReturn(true);
assertTrue(manager.userHasAccess(USER_ID));

// Mock — verifies interaction
AccessManager manager = new AccessManager(mockAuthService);
manager.userHasAccess(USER_ID);
verify(mockAuthService).isAuthenticated(USER_ID);

// Fake — lightweight real behavior
AuthenticationService fakeAuth = new FakeAuthenticationService();
AccessManager manager = new AccessManager(fakeAuth);
assertFalse(manager.userHasAccess(USER_ID));
fakeAuth.addAuthenticatedUser(USER_ID);
assertTrue(manager.userHasAccess(USER_ID));
```

### Increase Test Fidelity by Avoiding Mocks
When choosing a dependency for a test, prefer the highest-fidelity option that keeps the test fast and deterministic:
1. **Real implementation** — highest fidelity; use whenever it is fast, deterministic, and self-contained.
2. **Fake** — lightweight working substitute when the real dependency is slow, non-deterministic, or external (network/disk/clock).
3. **Mock/Stub** — last resort, or specifically for hard-to-trigger error paths (e.g., timeouts) or verifying side-effecting interactions.

Bad (low fidelity — mocks everything):
```java
@Mock OrderValidator validator;
@Mock PaymentProcessor processor;
ShoppingCart cart = new ShoppingCart(validator, processor);
```

Good (high fidelity — real validator, fake external payment processor):
```java
OrderValidator validator = createValidator();
PaymentProcessor processor = new FakePaymentProcessor();
ShoppingCart cart = new ShoppingCart(validator, processor);
```

### Don't Overuse Mocks
Heavy mocking makes tests hard to read, tightly coupled to implementation details, and prone to drifting out of sync with real dependencies.

Bad (mocking a chain of internal interactions):
```java
void shouldChargeCreditCard() {
  paymentProcessor = new PaymentProcessor(mockCreditCardServer);
  when(mockCreditCardServer.isServerAvailable()).thenReturn(true);
  when(mockCreditCardServer.beginTransaction()).thenReturn(mockTxManager);
  when(mockTxManager.getTransaction()).thenReturn(transaction);
  when(mockCreditCardServer.pay(transaction, creditCard, 500)).thenReturn(mockPayment);
  when(mockPayment.isOverMaxBalance()).thenReturn(false);

  paymentProcessor.processPayment(creditCard, Money.dollars(500));
  verify(mockCreditCardServer).pay(transaction, creditCard, 500);
}
```

Good (real/fake/hermetic server — tests behavior directly):
```java
void shouldChargeCreditCard() {
  paymentProcessor = new PaymentProcessor(fakeCreditCardServer);
  paymentProcessor.processPayment(creditCard, Money.dollars(500));
  assertEquals(500, fakeCreditCardServer.getMostRecentCharge(creditCard));
}
```
**Warning signs of mock overuse:** mocking more than one or two collaborators, stubbing more than one or two methods on a mock, or having to mentally step through production code line-by-line just to understand the test.

### Fake Your Way to Better Tests & Keep Fakes Simple
A fake is a small in-memory implementation of a port/interface:

```java
class FakeBlogService implements BlogService {
  private final Set<Post> posts = new HashSet<>();
  public void addPost(Post post) { posts.add(post); }
  public void deletePost(int id) {
    for (Post post : posts) {
      if (post.getId() == id) { posts.remove(post); return; }
    }
    throw new PostNotFoundException("No post with ID " + id);
  }
  public Set<Post> getAllPosts() { return posts; }
}
```
Guidelines for fakes:
- **Fake at the lowest boundary possible** (e.g., fake the storage/transport port rather than every service above it) so more real code executes and fewer fakes exist.
- **Test fakes against the same contract** as the real implementation (shared contract test suite) so fake and real behavior do not drift.
- **Keep fakes simple:** do not replicate complex production internals. If a dependency has a bloated interface, extract a narrow role interface (port) and implement a minimal fake for it.

Bad (over-engineered fake replicating complex behavior):
```cpp
void shouldEatCarrion() {
  FakeCondor mother;
  mother.imprint({&chick});
  while (!chick.hasFood()) {
    mother.eat();
    mother.scavenge(carrion);
    mother.randomlyDistributeFoodAmongYoungAndSelf();
  }
  chick.eat();
  assertTrue(carrion.wasEaten());
}
```

Good (narrow role interface + minimal fake):
```cpp
void shouldEatCarrion() {
  CondorFeedingPuppet mother(&testCarrion);
  chick.receiveFood(&mother);
  chick.eat();
  assertTrue(testCarrion.wasEaten());
}
```

### Don't Mock Types You Don't Own
Mocking third-party or external library types couples your tests to assumptions about that library's internals. Upgrades can break mocks even when production code is valid, or worse, silently introduce bugs when real library behavior changes (e.g., returning a new status like `SCHEDULED`) while your stale mock still returns `SUCCESS`.

Bad (mocking a third-party payment SDK directly):
```java
@Mock ThirdPartySalaryProcessor mockProcessor;
@Mock TransactionStrategy mockStrategy;
when(mockProcessor.addStrategy()).thenReturn(mockStrategy);
when(mockProcessor.paySalary()).thenReturn(TransactionStrategy.SUCCESS);
MyPaymentService service = new MyPaymentService(mockProcessor);
assertEquals(PaymentStatus.SUCCESS, service.sendPayment());
```

Instead:
- Use the real library implementation if it is fast and hermetic.
- Otherwise, wrap the external library behind a **port/adapter you own** (per Apollo's Hexagonal Architecture) and use a fake of your port in unit tests, backed by focused adapter/contract tests against the real dependency.

### Exercise Service Call Contracts in Tests
Mocking an RPC or remote service call cannot catch contract bugs (invalid content types, malformed URIs, protocol mismatches).

Bad (mocked contract — `plain/text` might be invalid and URI format is unverified):
```java
void shouldUploadFileToCloudStorage() {
  when(mockCloudService.write(request("testuser", "plain/text", ...)))
      .thenReturn(response("uploadId"));
  CloudUploader uploader = new CloudUploader(mockCloudService);
  Uri uri = uploader.uploadFile(new File("/path/to/foo.txt"));
  assertEquals(new Uri("/testuser/text/uploadId.txt"), uri);
}
```

Good (exercises a fake or hermetic local server implementing the contract):
```java
void shouldUploadFileToCloudStorage() {
  CloudUploader uploader = new CloudUploader(cloudService);
  Uri uri = uploader.uploadFile("/path/to/foo.txt");
  assertEquals(readContent("/path/to/foo.txt"), cloudService.retrieveFile(uri));
}
```

### Testing State vs. Testing Interactions
Prefer **state testing** (asserting return values or resulting state) over **interaction testing** (verifying specific method calls).

Good (state testing — verifies the output is actually sorted):
```java
void shouldSortNumbers() {
  NumberSorter sorter = new NumberSorter(quicksort, bubbleSort);
  assertEquals(List.of(1, 2, 3), sorter.sortNumbers(List.of(3, 1, 2)));
}
```

Usually unnecessary (interaction testing — passes even if sorting is broken):
```java
void shouldUseQuicksort() {
  NumberSorter sorter = new NumberSorter(mockQuicksort, mockBubbleSort);
  sorter.sortNumbers(List.of(3, 1, 2));
  verify(mockQuicksort).sort(List.of(3, 1, 2));
}
```
Test interactions only when *how* the work happens is part of the behavioral contract—for example: preventing duplicate side effects (sending an email only once), enforcing call budgets/caching (single disk/network read), or enforcing call ordering for concurrency safety.

### Only Verify State-Changing Method Calls
Method calls on collaborators fall into two categories:
- **State-changing:** side effects on the outside world (`sendEmail()`, `saveRecord()`, `addPermission()`).
- **Non-state-changing (queries):** read information without modifying anything (`isUserActive()`, `getPermissions()`).

Never verify that non-state-changing queries were called (unless specifically testing caching/call-count budgets). Stub them if needed to set up the scenario, then assert only the return value or state-changing side effect.

Bad (verifies internal read calls — brittle and noisy):
```java
void shouldAddPermissionToDatabase() {
  new UserAuthorizer(mockUserService, mockPermissionDb)
      .grantPermission(USER, READ_ACCESS);

  verify(mockUserService).isUserActive(USER);
  verify(mockPermissionDb).getPermissions(USER);
  verify(mockPermissionDb).isValidPermission(READ_ACCESS);
  verify(mockPermissionDb).addPermission(USER, READ_ACCESS);
}
```

Good (verifies only the state-changing call—or better, asserts state on a fake DB):
```java
void shouldAddPermissionToDatabase() {
  new UserAuthorizer(mockUserService, mockPermissionDb)
      .grantPermission(USER, READ_ACCESS);

  verify(mockPermissionDb).addPermission(USER, READ_ACCESS);
}
```

### Only Verify Relevant Method Arguments
When verifying an interaction, do not hardcode exact values for arguments unrelated to the behavior under test. Use matchers/wildcards for irrelevant arguments and verify them in their own focused tests.

Bad (breaks whenever `TitleBar` or `PromptStyle` changes):
```java
void shouldShowSpecialGreetingOnNewYearsDay() {
  fakeClock.setTime(NEW_YEARS_DAY);
  fakeUser.setName("Fake User");
  userGreeter.displayGreeting();
  verify(mockUserPrompter).updatePrompt(
      "Hi Fake User! Happy New Year!", TitleBar.of("2018-01-01"), PromptStyle.NORMAL);
}
```

Good (each test verifies only the argument relevant to its behavior):
```java
void shouldShowSpecialGreetingOnNewYearsDay() {
  fakeClock.setTime(NEW_YEARS_DAY);
  userGreeter.displayGreeting();
  verify(mockUserPrompter).updatePrompt(contains("Happy New Year!"), any(), any());
}

void shouldIncludeUserNameInGreeting() {
  fakeUser.setName("Fake User");
  userGreeter.displayGreeting();
  verify(mockUserPrompter).updatePrompt(contains("Hi Fake User!"), any(), any());
}
```
