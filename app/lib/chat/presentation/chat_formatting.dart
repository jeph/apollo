import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';

const List<String> _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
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

enum ConversationDateBucket {
  today('Today'),
  yesterday('Yesterday'),
  earlier('Earlier');

  new(this.label);

  final String label;
}

typedef ConversationDateSection = ({
  String label,
  List<Conversation> conversations,
});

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
  final month = _shortMonthNames[localTime.month - 1];
  return '$weekday $month ${localTime.day}';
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
    return _weekdayNames[local.weekday - 1].substring(0, 3);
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
  final sections = <ConversationDateBucket, List<Conversation>>{};
  for (final conversation in conversations) {
    final bucket = classifyConversationDateBucket(
      conversation.updatedAt,
      now: now,
    );
    (sections[bucket] ??= []).add(conversation);
  }
  return [
    for (final bucket in ConversationDateBucket.values)
      if (sections[bucket] case final conversations?)
        (label: bucket.label, conversations: conversations),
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

String formatVoiceDuration(Duration time) {
  final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '${time.inMinutes}:$seconds';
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
