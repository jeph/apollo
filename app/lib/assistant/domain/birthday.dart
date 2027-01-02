typedef Birthday = ({int month, int day});

/// As ISO 8601 writes it, `--03-07` for March 7.
String encodeBirthday(Birthday birthday) =>
    '--${'${birthday.month}'.padLeft(2, '0')}'
    '-${'${birthday.day}'.padLeft(2, '0')}';

const _leapYear = 2024;

int longestMonthLength(int month) => DateTime.utc(_leapYear, month + 1, 0).day;
