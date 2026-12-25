import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/unfinished_save.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/widgets/kdbx_comparison_list.dart';
import 'package:authpass/utils/format_utils.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

/// Shows what restoring an interrupted save changes. Returns whether to do it,
/// or null if the user went back to the question.
class UnfinishedSaveScreen extends StatelessWidget {
  const UnfinishedSaveScreen({super.key, required this.save});

  final UnfinishedSave save;

  static Route<bool> route(UnfinishedSave save) => MaterialPageRoute(
    settings: const RouteSettings(name: '/unfinishedSave'),
    builder: (context) => UnfinishedSaveScreen(save: save),
  );

  /// With less space than this, the buttons scroll with the changes.
  static const _minHeightForFixedAnswer = 480.0;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final changes = save.changes ?? const KdbxComparison();
    return Scaffold(
      appBar: AppBar(title: Text(loc.interruptedSaveTitle)),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final answer = _Answer(count: changes.length);
            final isFixed =
                constraints.maxHeight >=
                MediaQuery.textScalerOf(
                  context,
                ).scale(_minHeightForFixedAnswer);
            return Column(
              children: [
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: _Summary(save: save, count: changes.length),
                      ),
                      SliverKdbxComparison(comparison: changes),
                      SliverToBoxAdapter(child: _Notes(changes: changes)),
                      if (!isFixed) ...[
                        SliverToBoxAdapter(child: answer),
                      ],
                    ],
                  ),
                ),
                if (isFixed) ...[
                  answer,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.save, required this.count});

  final UnfinishedSave save;
  final int count;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final format = context.watch<FormatUtils>();
    final savedAt = save.fileSavedAt;
    final lastChange = save.lastChangeInFile;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final dates = [
      if (savedAt != null) ...[
        (loc.unfinishedSaveFileDate, savedAt),
      ] else if (lastChange != null) ...[
        (loc.unfinishedSaveLastChange, lastChange),
      ],
      (loc.unfinishedSaveKeptDate, save.copy.savedAt),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(loc.unfinishedSaveSummary(count)),
          Table(
            columnWidths: const {
              // A long label must leave space for the date.
              0: MinColumnWidth(
                IntrinsicColumnWidth(),
                FractionColumnWidth(0.5),
              ),
              1: FlexColumnWidth(),
            },
            children: [
              for (final (label, date) in dates) ...[
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 12, bottom: 2),
                      child: Text(label, style: style),
                    ),
                    Text(format.formatDateFull(date), style: style),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.changes});

  final KdbxComparison changes;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final password = context.watch<CommonFields>().password.key;
    final changedEntries = changes.objects.where(
      (change) => change.kind == DifferenceKind.changed && !change.isGroup,
    );
    final changedPassword = changedEntries.any(
      (change) => change.values.any(
        (value) =>
            value.value == ComparedValue.field &&
            KdbxKey(value.name!) == password &&
            value.before != null &&
            value.after != null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(16),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (changedPassword) ...[
              Text(loc.unfinishedSavePasswordHint),
            ],
            Text(loc.unfinishedSaveRest),
            if (changedEntries.isNotEmpty) ...[
              Text(loc.unfinishedSaveHistory),
            ],
          ],
        ),
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: colors.onSurface.withValues(alpha: 0.2)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(loc.unfinishedSaveWarning(count)),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(loc.unfinishedSaveDiscard),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(loc.interruptedSaveRestore),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
