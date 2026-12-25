import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/database_comparison.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/kdbx_comparison_list.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/theme_utils.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Lists what is different in two databases.
///
/// Owns the [comparison]. A database which was only decrypted for it is dropped
/// when this closes. It also closes once an open database is closed or the app
/// is locked.
class CompareDatabasesScreen extends StatefulWidget {
  const CompareDatabasesScreen({
    super.key,
    required this.comparison,
    required this.lockEpoch,
  });

  final DatabaseComparison comparison;

  /// The [KdbxBloc.lockEpoch] for which the databases may be shown.
  final int lockEpoch;

  static Route<void> route(
    DatabaseComparison comparison, {
    required int lockEpoch,
  }) => MaterialPageRoute(
    settings: const RouteSettings(name: '/compareDatabases'),
    builder: (context) =>
        CompareDatabasesScreen(comparison: comparison, lockEpoch: lockEpoch),
  );

  @override
  State<CompareDatabasesScreen> createState() => _CompareDatabasesScreenState();
}

class _CompareDatabasesScreenState extends State<CompareDatabasesScreen> {
  /// Null once the content was dropped.
  late DatabaseComparison? _comparison = widget.comparison;
  late final StreamSubscription<OpenedKdbxFiles> _openedFiles;
  AndroidCredentialLock? _lock;

  @override
  void initState() {
    super.initState();
    final kdbxBloc = context.read<KdbxBloc>();
    _openedFiles = kdbxBloc.openedFilesChanged.listen((files) {
      final comparison = _comparison;
      if (comparison == null) {
        return;
      }
      final areOpen = [comparison.older, comparison.newer]
          .where((database) => database.isOpen)
          .every(
            (database) => files.values.any(
              (opened) => identical(opened.kdbxFile, database.file),
            ),
          );
      if (!areOpen) {
        _close();
      }
    });
    // With unsaved changes, a lock keeps the files and only covers the screen.
    _lock = context.read<AndroidCredentialLock?>()?..addListener(_close);
    if (kdbxBloc.lockEpoch != widget.lockEpoch) {
      // Locked after the route was pushed, but before this could listen.
      _dropContent();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _close();
        }
      });
    }
  }

  @override
  void dispose() {
    _lock?.removeListener(_close);
    _openedFiles.cancel();
    _dropContent();
    super.dispose();
  }

  void _dropContent() {
    _comparison?.older.dispose();
    _comparison?.newer.dispose();
    _comparison = null;
  }

  void _close() {
    setState(_dropContent);
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final comparison = _comparison;
    return Scaffold(
      appBar: AppBar(title: Text(loc.compareDatabasesTitle)),
      body: comparison == null
          ? null
          : SafeArea(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: _Databases(
                      comparison: comparison,
                      onSwap: () =>
                          setState(() => _comparison = comparison.swapped()),
                    ),
                  ),
                  if (comparison.hasNothingInCommon) ...[
                    SliverToBoxAdapter(
                      child: _NothingInCommon(comparison: comparison),
                    ),
                  ] else ...[
                    if (comparison.differences.isEmpty) ...[
                      SliverToBoxAdapter(
                        child: _Message(
                          icon: Icons.check_circle_outline,
                          title: loc.compareDatabasesNoDifferencesTitle,
                          body: loc.compareDatabasesNoDifferencesBody,
                        ),
                      ),
                    ] else ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Text(
                            loc.compareDatabasesCount(
                              comparison.differences.length,
                            ),
                          ),
                        ),
                      ),
                      SliverKdbxComparison(comparison: comparison.differences),
                    ],
                    SliverToBoxAdapter(child: _Notes(comparison: comparison)),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Databases extends StatelessWidget {
  const _Databases({required this.comparison, required this.onSwap});

  final DatabaseComparison comparison;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final format = context.watch<FormatUtils>();
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sameName = comparison.older.name == comparison.newer.name;
    final databases = [
      (loc.compareDatabasesOlder, comparison.older),
      (loc.compareDatabasesNewer, comparison.newer),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // The dark theme has the same color for all kinds of surfaces.
          color: theme.colorScheme.onSurface.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Table(
                  columnWidths: const {
                    // A long label must leave space for the name.
                    0: MinColumnWidth(
                      IntrinsicColumnWidth(),
                      FractionColumnWidth(0.4),
                    ),
                    1: FlexColumnWidth(),
                  },
                  children: [
                    for (final (label, database) in databases) ...[
                      TableRow(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(0, 6, 12, 6),
                            child: Text(label, style: style),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  database.name,
                                  style: theme.textTheme.bodyLarge,
                                ),
                                if (database.path case final path?
                                    when sameName) ...[
                                  Text(path, style: style),
                                ],
                                if (database.lastChange case final date?) ...[
                                  Text(
                                    loc.compareDatabasesLastChange(
                                      format.formatDateFull(date),
                                    ),
                                    style: style,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.swap_vert),
                tooltip: loc.compareDatabasesSwap,
                onPressed: onSwap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      child: Column(
        spacing: 12,
        children: [
          Icon(
            icon,
            size: 64,
            color: theme.isDarkTheme
                ? theme.colorScheme.secondary
                : theme.colorScheme.primary,
          ),
          Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
          ),
          Text(
            body,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _NothingInCommon extends StatelessWidget {
  const _NothingInCommon({required this.comparison});

  final DatabaseComparison comparison;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      children: [
        _Message(
          icon: Icons.link_off,
          title: loc.compareDatabasesNothingInCommonTitle,
          body: loc.compareDatabasesNothingInCommonBody,
        ),
        for (final database in [comparison.older, comparison.newer]) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Text(loc.compareDatabasesEntries(database.name)),
                ),
                Text(database.entryCount.toString()),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.comparison});

  final DatabaseComparison comparison;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            for (final database in [comparison.older, comparison.newer]) ...[
              if (database.hasDuplicates) ...[
                Text(loc.compareDatabasesDuplicates(database.name)),
              ],
            ],
            Text(loc.compareDatabasesNotCompared),
          ],
        ),
      ),
    );
  }
}
