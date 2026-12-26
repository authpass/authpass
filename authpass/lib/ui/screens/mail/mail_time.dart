import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// How many midnights are between [date] and now.
int _daysAgo(DateTime date) {
  final now = clock.now().toLocal();
  final local = date.toLocal();
  // In UTC every day has 24 hours.
  return DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
}

String _time(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Today, yesterday or a month.
String mailDay(BuildContext context, DateTime date) {
  final loc = AppLocalizations.of(context);
  return switch (_daysAgo(date)) {
    // The clock of the server can be ahead.
    <= 0 => loc.mailToday,
    1 => loc.mailYesterday,
    _ => MaterialLocalizations.of(context).formatMonthYear(date.toLocal()),
  };
}

/// As short as possible. With [belowDay], [mailDay] is above it.
String mailShortTime(
  BuildContext context,
  DateTime date, {
  required bool belowDay,
}) {
  if (_daysAgo(date) <= (belowDay ? 1 : 0)) {
    return _time(context, date);
  }
  final local = date.toLocal();
  final material = MaterialLocalizations.of(context);
  return local.year == clock.now().toLocal().year
      ? material.formatShortMonthDay(local)
      : material.formatCompactDate(local);
}

String mailDateAndTime(BuildContext context, DateTime date) {
  final day = _daysAgo(date) <= 1
      ? mailDay(context, date)
      : MaterialLocalizations.of(context).formatShortDate(date.toLocal());
  return nonNls('$day, ${_time(context, date)}');
}
