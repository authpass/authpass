import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

/// How many midnights are between [date] and now. Negative if [date] is on
/// another day in the future.
int daysAgo(DateTime date) {
  final now = clock.now().toLocal();
  final local = date.toLocal();
  // In UTC every day has 24 hours.
  return DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
}

/// Hours and minutes, the way this device shows them.
String formatTime(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
