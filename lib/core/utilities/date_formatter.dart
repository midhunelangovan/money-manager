import 'package:intl/intl.dart';

class DateFormatter {
  static final _dayMonthYear = DateFormat('dd MMM yyyy');
  static final _dayMonth = DateFormat('dd MMM');
  static final _monthYear = DateFormat('MMMM yyyy');
  static final _isoDate = DateFormat('yyyy-MM-dd');
  static final _isoDateTime = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final _backupStamp = DateFormat('yyyy-MM-dd_HHmmss');

  static String format(DateTime date) => _dayMonthYear.format(date);
  static String formatDate(DateTime date) => _dayMonthYear.format(date);
  static String formatTime(DateTime date) => DateFormat('h:mm a').format(date);
  static String formatDateAndTime(DateTime date) => '${_dayMonthYear.format(date)}, ${DateFormat('h:mm a').format(date)}';
  static String formatRelativeDateAndTime(DateTime date) =>
      '${formatRelative(date)}, ${formatTime(date)}';

  /// Distinguishes transactions with an actual recorded time from date-only records (midnight 00:00:00.000).
  ///
  /// A midnight timestamp is treated as an actual 12:00 AM time only when [createdAt]
  /// is on the same calendar day at 00:00; otherwise it is treated as date-only.
  static bool hasRecordedTime(DateTime date, {DateTime? createdAt}) {
    final isMidnight =
        date.hour == 0 && date.minute == 0 && date.second == 0 && date.millisecond == 0;
    if (!isMidnight) return true;
    if (createdAt != null &&
        createdAt.year == date.year &&
        createdAt.month == date.month &&
        createdAt.day == date.day &&
        createdAt.hour == 0 &&
        createdAt.minute == 0) {
      return true;
    }
    return false;
  }

  /// Formats a transaction's timestamp consistently without inventing a fake `12:00 AM`
  /// for date-only transactions.
  static String formatTransactionTimestamp(
    DateTime date, {
    DateTime? createdAt,
    bool showDate = false,
  }) {
    final hasTime = hasRecordedTime(date, createdAt: createdAt);
    if (showDate) {
      final dateLabel = formatRelative(date);
      return hasTime ? '$dateLabel, ${formatTime(date)}' : dateLabel;
    }
    return hasTime ? formatTime(date) : '';
  }
  static String formatShort(DateTime date) => _dayMonth.format(date);
  static String formatMonthYear(DateTime date) => _monthYear.format(date);
  static String formatFullWithDay(DateTime date) => DateFormat('MMMM d, yyyy (E)').format(date);
  static String formatIso(DateTime date) => _isoDate.format(date);
  static String formatIsoDateTime(DateTime date) => _isoDateTime.format(date);
  static String formatBackupStamp(DateTime date) => _backupStamp.format(date);

  static String formatRelative(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final itemDate = DateTime(date.year, date.month, date.day);
    final difference = today.difference(itemDate).inDays;

    if (difference == 0) return 'Today';
    if (difference == 1) return 'Yesterday';
    if (difference == -1) return 'Tomorrow';
    if (difference > 1 && difference < 7) {
      return DateFormat('EEEE').format(date); // Day of week
    }
    if (date.year == now.year) {
      return _dayMonth.format(date);
    }
    return _dayMonthYear.format(date);
  }
}
