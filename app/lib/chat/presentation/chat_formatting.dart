import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:meta/meta.dart';

const List<String> _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _shortWeekdayNames = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _shortMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

enum ConversationDateBucket { today, yesterday, earlier }

@immutable
final class ConversationDateSection {
  new({required this.bucket, required List<Conversation> conversations})
    : conversations = List<Conversation>.unmodifiable(conversations);

  final ConversationDateBucket bucket;
  final List<Conversation> conversations;

  String get label => switch (bucket) {
    ConversationDateBucket.today => 'Today',
    ConversationDateBucket.yesterday => 'Yesterday',
    ConversationDateBucket.earlier => 'Earlier',
  };
}

String formatTimeOfDayGreeting(DateTime localTime) {
  final hour = localTime.hour;
  if (hour < 12) {
    return 'Good morning';
  }
  if (hour < 17) {
    return 'Good afternoon';
  }
  return 'Good evening';
}

String formatLongCalendarDate(DateTime localTime) {
  final weekday = _weekdayNames[localTime.weekday - 1];
  final month = _monthNames[localTime.month - 1];
  return '$weekday ${localTime.day} $month';
}

String formatConversationTimestamp(
  DateTime timestamp, {
  required DateTime now,
}) {
  final local = timestamp.toLocal();
  final localNow = now.toLocal();
  if (isSameLocalDay(local, localNow)) {
    return formatClockTime(local);
  }
  final month = _shortMonthNames[local.month - 1];
  return '${local.day} $month';
}

String formatConversationListTimestamp(
  DateTime timestamp, {
  required DateTime now,
}) {
  final local = timestamp.toLocal();
  final localNow = now.toLocal();
  if (isSameLocalDay(local, localNow)) {
    return formatClockTime(local);
  }
  final dayDifference = _localCalendarDayDifference(local, localNow);
  if (dayDifference >= 1 && dayDifference <= 6) {
    return _shortWeekdayNames[local.weekday - 1];
  }
  final month = _shortMonthNames[local.month - 1];
  if (local.year != localNow.year) {
    return '${local.day} $month ${local.year}';
  }
  return '${local.day} $month';
}

ConversationDateBucket classifyConversationDateBucket(
  DateTime timestamp, {
  required DateTime now,
}) {
  final dayDifference = _localCalendarDayDifference(
    timestamp.toLocal(),
    now.toLocal(),
  );
  if (dayDifference <= 0) {
    return ConversationDateBucket.today;
  }
  if (dayDifference == 1) {
    return ConversationDateBucket.yesterday;
  }
  return ConversationDateBucket.earlier;
}

List<ConversationDateSection> groupConversationsByDate(
  List<Conversation> conversations, {
  required DateTime now,
}) {
  final today = <Conversation>[];
  final yesterday = <Conversation>[];
  final earlier = <Conversation>[];
  for (final conversation in conversations) {
    switch (classifyConversationDateBucket(conversation.updatedAt, now: now)) {
      case ConversationDateBucket.today:
        today.add(conversation);
      case ConversationDateBucket.yesterday:
        yesterday.add(conversation);
      case ConversationDateBucket.earlier:
        earlier.add(conversation);
    }
  }
  return <ConversationDateSection>[
    if (today.isNotEmpty)
      ConversationDateSection(
        bucket: ConversationDateBucket.today,
        conversations: today,
      ),
    if (yesterday.isNotEmpty)
      ConversationDateSection(
        bucket: ConversationDateBucket.yesterday,
        conversations: yesterday,
      ),
    if (earlier.isNotEmpty)
      ConversationDateSection(
        bucket: ConversationDateBucket.earlier,
        conversations: earlier,
      ),
  ];
}

int _localCalendarDayDifference(DateTime earlier, DateTime later) {
  final earlierDate = DateTime.utc(earlier.year, earlier.month, earlier.day);
  final laterDate = DateTime.utc(later.year, later.month, later.day);
  return laterDate.difference(earlierDate).inDays;
}

String formatClockTime(DateTime localTime) {
  final hour24 = localTime.hour;
  final period = hour24 >= 12 ? 'PM' : 'AM';
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final minute = localTime.minute.toString().padLeft(2, '0');
  return '$hour12:$minute $period';
}

String? formatConnectionBannerSubtitle(ChatConnectionSnapshot snapshot) {
  if (!snapshot.isUnreachable) {
    return null;
  }
  return switch (snapshot.unreachableReason!) {
    ChatUnreachableReason.relay => "Can't reach the relay",
    ChatUnreachableReason.hermes => 'Hermes is out of reach',
  };
}

String? formatConnectionStatusLine(ChatConnectionSnapshot snapshot) {
  if (!snapshot.isUnreachable) {
    return null;
  }
  final since = snapshot.disconnectedSince;
  if (since == null) {
    return null;
  }
  final formattedTime = formatClockTime(since.toLocal());
  return switch (snapshot.unreachableReason!) {
    ChatUnreachableReason.relay =>
      'No answer from the relay since $formattedTime',
    ChatUnreachableReason.hermes => 'Connection lost at $formattedTime',
  };
}

bool isSameLocalDay(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  return localA.year == localB.year &&
      localA.month == localB.month &&
      localA.day == localB.day;
}

String resolveConversationDisplayTitle(Conversation? conversation) {
  final title = conversation?.title?.trim();
  if (title != null && title.isNotEmpty) {
    return title;
  }
  final preview = conversation?.latestMessagePreview?.trim();
  if (preview != null && preview.isNotEmpty) {
    return preview;
  }
  return defaultConversationTitle;
}
