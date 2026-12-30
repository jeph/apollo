typedef Birthday = ({int month, int day});

const _leapYear = 2024;

int longestMonthLength(int month) => DateTime.utc(_leapYear, month + 1, 0).day;
