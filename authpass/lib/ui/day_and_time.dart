import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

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

/// When something happened, within a sentence. Only says the time if it was
/// today or yesterday, or [withTime].
String momentInSentence(
  BuildContext context,
  DateTime date, {
  bool withTime = false,
}) {
  final loc = AppLocalizations.of(context);
  final material = MaterialLocalizations.of(context);
  final local = date.toLocal();
  final time = formatTime(context, date);
  final days = daysAgo(date);
  // The clock of another device can be ahead.
  if (days <= 0) {
    return loc.timeToday(time);
  }
  if (days == 1) {
    return loc.timeYesterday(time);
  }
  final day = local.year == clock.now().toLocal().year
      ? material.formatShortMonthDay(local)
      : material.formatShortDate(local);
  return withTime ? nonNls('$day, $time') : day;
}

/// The day of [date] as a heading.
String dayHeading(BuildContext context, DateTime date) {
  final loc = AppLocalizations.of(context);
  final material = MaterialLocalizations.of(context);
  final local = date.toLocal();
  return switch (daysAgo(date)) {
    <= 0 => loc.mailToday,
    1 => loc.mailYesterday,
    _ =>
      local.year == clock.now().toLocal().year
          ? material.formatMediumDate(local)
          : material.formatShortDate(local),
  };
}
