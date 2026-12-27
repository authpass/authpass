import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Today, yesterday or a month.
String mailDay(BuildContext context, DateTime date) {
  final loc = AppLocalizations.of(context);
  return switch (daysAgo(date)) {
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
  if (daysAgo(date) <= (belowDay ? 1 : 0)) {
    return formatTime(context, date);
  }
  final local = date.toLocal();
  final material = MaterialLocalizations.of(context);
  return local.year == clock.now().toLocal().year
      ? material.formatShortMonthDay(local)
      : material.formatCompactDate(local);
}

String mailDateAndTime(BuildContext context, DateTime date) {
  final day = daysAgo(date) <= 1
      ? mailDay(context, date)
      : MaterialLocalizations.of(context).formatShortDate(date.toLocal());
  return nonNls('$day, ${formatTime(context, date)}');
}
