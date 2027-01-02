import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';

/// Something new in a chat or the Inbox. `messageId` is null when it isn't a
/// message.
typedef ChatNews = ({DateTime at, int? messageId});

/// `news` are the chats with something new, and `inboxConversationId` when the
/// Inbox has. It is `complete` when Apollo is in front and up to date with
/// Hermes, so what isn't listed has no news.
/// `lastChat` is the one last used in the assistant, or null when Hermes hasn't
/// seen that one yet. `needsAnswer` tells whether Hermes waits there for an
/// answer, seen or not. It is null while Apollo can't know.
typedef AssistantBubbleReport = ({
  Map<String, ChatNews> news,
  String? lastChat,
  bool? needsAnswer,
  bool complete,
});

/// What the assistant's bubble shows and opens, also while Apollo isn't
/// running. Whoever draws the bubble reads it too.
/// What waits for the user, from any chat or the Inbox.
enum BubbleNews {
  none,
  something,

  /// Hermes needs an answer in the last chat.
  question,
}

abstract interface class AssistantBubbleRepository() {
  /// Something here changed while Apollo runs.
  Stream<void> get changes;

  Future<BubbleNews> news();

  /// Whether the bubble stays without a chat or a call, which it only does
  /// while Apollo is paired.
  Future<bool> stays();

  /// Lets it stay although the user doesn't always want it, as after a call
  /// that ended beside it.
  Future<void> setPinned({required bool pinned});

  Future<bool> isAlwaysShown();

  Future<void> setAlwaysShown({required bool shown});

  /// The hat that Pip wears now, which changes by itself during a rotation.
  Future<PipHat> pipHat();

  Future<void> setPipHat(PipHat hat);

  /// When Pip last changed his hat by himself.
  Future<DateTime?> pipHatChanged();

  /// Pip picked this hat himself.
  Future<void> changePipHat(PipHat hat, {required DateTime at});

  Future<PipHatRotation> pipHatRotation();

  Future<void> setPipHatRotation(PipHatRotation rotation);

  /// Whether Pip wears the hat of a US holiday on that day, instead of the one
  /// that was chosen or picked. Whoever draws the bubble knows the days.
  Future<bool> overridesHatOnHolidays();

  Future<void> setOverridesHatOnHolidays({required bool overrides});

  /// When Pip wears the birthday cake, also if that is a holiday.
  Future<Birthday?> birthday();

  Future<void> setBirthday(Birthday? birthday);

  Future<PipBedtime> pipBedtime();

  Future<void> setPipBedtime(PipBedtime bedtime);

  Future<void> report(AssistantBubbleReport report);

  Future<void> addNews(String conversationId, ChatNews news);

  Future<void> markRead(String conversationId, int throughId);

  /// Forgets that Hermes waits for an answer in this chat.
  Future<void> markAnswered(String conversationId);

  /// Forgets everything about the chats, but not the settings.
  Future<void> forgetChats();
}
