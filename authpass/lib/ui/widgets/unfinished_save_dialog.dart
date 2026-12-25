import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/unfinished_save_screen.dart';
import 'package:authpass/ui/widgets/kdbx_comparison_list.dart';
import 'package:authpass/utils/format_utils.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Asks whether to restore the last changes. See [show].
class UnfinishedSaveDialog extends StatelessWidget {
  const UnfinishedSaveDialog({
    super.key,
    required this.fileName,
    required this.save,
  });

  final String fileName;
  final UnfinishedSave save;

  /// The user can only close it with an answer. Otherwise the copy might never
  /// be offered again: it cannot be read any more once the master password was
  /// changed. So null means that its route was removed.
  static Future<bool?> show(
    BuildContext context, {
    required String fileName,
    required UnfinishedSave save,
  }) => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    routeSettings: const RouteSettings(name: '/dialog/unfinishedSave'),
    builder: (context) => PopScope(
      canPop: false,
      child: UnfinishedSaveDialog(fileName: fileName, save: save),
    ),
  );

  Future<void> _showChanges(BuildContext context) async {
    final navigator = Navigator.of(context);
    final answer = await navigator.push(UnfinishedSaveScreen.route(save));
    if (answer != null && context.mounted) {
      navigator.pop(answer);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final date = context.watch<FormatUtils>().formatDateFull(
      save.copy.savedAt,
    );
    final changes = save.changes;
    return AlertDialog(
      scrollable: true,
      title: Text(loc.interruptedSaveTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (changes == null || changes.isEmpty) ...[
            Text(loc.unfinishedSaveBody(fileName, date)),
          ] else ...[
            Text(
              loc.unfinishedSaveChangesBody(fileName, date, changes.length),
            ),
            _FirstChanges(changes: changes),
            Text(loc.unfinishedSaveWarning(changes.length)),
          ],
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _showChanges(context),
            child: Text(loc.unfinishedSaveMoreInfo),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(loc.unfinishedSaveDiscard),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(loc.interruptedSaveRestore),
        ),
      ],
    );
  }
}

class _FirstChanges extends StatelessWidget {
  const _FirstChanges({required this.changes});

  final KdbxComparison changes;

  static const _maxShown = 3;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final commonFields = context.watch<CommonFields>();
    final objects = changes.objects.take(_maxShown).toList();
    final settings = objects.length < _maxShown
        ? changes.settings
        : const <ValueDifference>[];
    final hidden = changes.length - objects.length - settings.length;
    final lines = [
      for (final change in objects) ...[
        (
          loc.comparisonTitle(change),
          loc.comparisonSummary(change, commonFields),
        ),
      ],
      if (settings.isNotEmpty) ...[
        (
          loc.comparisonDatabase,
          loc.comparisonChanged(
            loc.comparisonValueNames(settings, commonFields),
          ),
        ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        for (final (title, summary) in lines) ...[
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                TextSpan(text: [Nls.NL, summary].join()),
              ],
            ),
          ),
        ],
        if (hidden > 0) ...[
          Text(loc.unfinishedSaveMore(hidden)),
        ],
      ],
    );
  }
}
