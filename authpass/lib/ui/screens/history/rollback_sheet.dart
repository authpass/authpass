import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/history/event_words.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Shows what [rollback] changes in the whole vault, and does it if the user
/// agrees.
Future<void> showRollback(BuildContext context, VaultRollback rollback) async {
  final actions = GroupActions.of(context);
  // What this was opened from can be gone once the vault changed.
  final root = Navigator.of(context, rootNavigator: true).context;
  final when = momentInSentence(context, rollback.time, withTime: true);
  var shown = rollback;
  while (root.mounted) {
    final agreed = await showGroupSheet<bool>(
      root,
      routeName: nonNls('/history/back'),
      isTall: true,
      builder: (context) => _RollbackSheet(
        rollback: shown,
        when: when,
        isChanged: shown != rollback,
      ),
    );
    if (agreed != true) {
      return;
    }
    // Another device can have changed something since this was opened.
    final current = VaultRollback.of(rollback.file, rollback.time);
    if (current.isSameAs(shown)) {
      actions.goBack(current, when: when);
      return;
    }
    shown = current;
  }
}

typedef _Item = ({KdbxObject object, String? detail});

class _RollbackSheet extends StatelessWidget {
  const _RollbackSheet({
    required this.rollback,
    required this.when,
    required this.isChanged,
  });

  final VaultRollback rollback;
  final String when;

  /// Whether the user agreed to something else before.
  final bool isChanged;

  @override
  Widget build(BuildContext context) {
    if (!context.watch<OpenedKdbxFiles>().isOpen(rollback.file)) {
      // This can still be there for a moment after the vault was locked.
      return const SizedBox.shrink();
    }
    final words = EventWords.of(context);
    final loc = words.loc;
    final theme = Theme.of(context);
    final faint = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final warnings = _warnings(words);
    final notes = [
      if (rollback.unknown.isNotEmpty) ...[
        loc.rollbackUnknown(rollback.unknown.length),
      ],
      if (rollback.unplaced.isNotEmpty) ...[
        loc.rollbackUnplaced(GroupActions.countOf(loc, rollback.unplaced)),
      ],
      if (rollback.kept.isNotEmpty) ...[
        loc.rollbackKept(GroupActions.countOf(loc, rollback.kept)),
      ],
      if (rollback.outside.isNotEmpty) ...[
        loc.rollbackOutside(GroupActions.countOf(loc, rollback.outside)),
      ],
      if (rollback.deletedForGood > 0) ...[
        loc.rollbackDeletedForGood(rollback.deletedForGood),
      ],
      if (rollback.isMasterPasswordNewer) ...[loc.rollbackMasterPassword],
      rollback.keepsVersions ? loc.rollbackNothingLost : loc.rollbackNoVersions,
    ];
    final content = [
      if (isChanged) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(loc.rollbackChanged),
        ),
      ],
      if (warnings.isNotEmpty) ...[_Warnings(warnings)],
      ..._section(
        context,
        words,
        (what) => loc.rollbackRestored(what),
        [
          for (final (:object, :to) in rollback.restored) ...[
            (
              object: object,
              detail: loc.restoreTo(words.groupName(to)),
            ),
          ],
        ],
      ),
      ..._section(
        context,
        words,
        (what) => loc.rollbackValues(what),
        [
          for (final (:entry, version: _, :parts) in rollback.values) ...[
            (object: entry, detail: words.partNames(parts)),
          ],
        ],
      ),
      ..._section(
        context,
        words,
        (what) => loc.rollbackMoved(what),
        [
          for (final (:object, :to) in rollback.moved) ...[
            (
              object: object,
              detail: loc.restoreTo(words.groupName(to)),
            ),
          ],
        ],
      ),
      ..._section(
        context,
        words,
        (what) => loc.rollbackTrashed(what),
        [
          for (final object in rollback.trashed) ...[
            (
              object: object,
              detail: switch (object) {
                KdbxGroup() => switch (rollback.contentsOf(object)) {
                  [] => null,
                  final contents => GroupActions.countOf(loc, contents),
                },
                KdbxObject(:final parent?) => words.groupName(
                  parent,
                ),
                _ => null,
              },
            ),
          ],
        ],
      ),
      const SizedBox(height: 8),
      for (final note in notes) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(note, style: faint),
        ),
      ],
    ];
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              // The time is at the end. With large text, all of it only has
              // room if it can scroll.
              GroupSheetTitle(loc.rollbackTitle(when), maxLines: null),
              // One by one, as there can be thousands.
              for (final child in content) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: child,
                ),
              ],
            ],
          ),
        ),
        GroupSheetActions(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(loc.rollbackConfirm),
            ),
          ],
        ),
      ],
    );
  }

  /// What may lock somebody out of an account.
  List<String> _warnings(EventWords words) => [
    for (final (:entry, :version, :parts) in rollback.values) ...[
      for (final part in parts) ...[
        if (_warning(words, entry, version, part) case final warning?) ...[
          warning,
        ],
      ],
    ],
  ];

  String? _warning(
    EventWords words,
    KdbxEntry entry,
    KdbxEntry version,
    EntryPart part,
  ) {
    if (!part.isIn(entry)) {
      return null;
    }
    final loc = words.loc;
    final name = GroupActions.nameOf(loc, entry);
    final isOlder = part.isIn(version);
    return switch (part) {
      PasskeyPart() =>
        isOlder
            ? loc.rollbackOlderPasskey(name)
            : rollback.keepsVersions
            ? loc.rollbackLosesPasskey(name)
            : loc.rollbackLosesPasskeyForGood(name),
      CodePart() =>
        isOlder
            ? loc.rollbackOlderCode(name)
            : rollback.keepsVersions
            ? loc.rollbackLosesCode(name)
            : loc.rollbackLosesCodeForGood(name),
      _ => null,
    };
  }

  List<Widget> _section(
    BuildContext context,
    EventWords words,
    String Function(String what) title,
    List<_Item> items,
  ) => [
    if (items.isNotEmpty) ...[
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Semantics(
          header: true,
          child: Text(
            title(
              GroupActions.countOf(words.loc, [
                for (final (:object, detail: _) in items) ...[object],
              ]),
            ),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ),
      for (final item in items) ...[_ItemTile(item, words)],
    ],
  ];
}

class _Warnings extends StatelessWidget {
  const _Warnings(this.texts);

  final List<String> texts;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Icon(AppIcons.warning, color: colors.onErrorContainer),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                for (final text in texts) ...[
                  Text(text, style: TextStyle(color: colors.onErrorContainer)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile(this.item, this.words);

  final _Item item;
  final EventWords words;

  @override
  Widget build(BuildContext context) {
    final (:object, :detail) = item;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: switch (object) {
        KdbxEntry() => EntryAvatar(
          vm: EntryViewModel(object, context.read<KdbxBloc>()),
        ),
        KdbxGroup() => SizedBox(width: 40, child: GroupIcon(group: object)),
        _ => null,
      },
      title: Text(GroupActions.nameOf(words.loc, object)),
      subtitle: detail == null ? null : Text(detail),
    );
  }
}
