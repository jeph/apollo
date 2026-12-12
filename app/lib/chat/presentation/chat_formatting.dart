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

String formatClockTime(DateTime localTime) {
  final hour24 = localTime.hour;
  final period = hour24 >= 12 ? 'PM' : 'AM';
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final minute = localTime.minute.toString().padLeft(2, '0');
  return '$hour12:$minute $period';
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
