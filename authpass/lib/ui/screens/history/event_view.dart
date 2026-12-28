import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/history/event_list.dart';
import 'package:authpass/ui/screens/history/event_words.dart';
import 'package:authpass/ui/screens/history/rollback_sheet.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/ui/widgets/entry_part_value.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// What happened exactly, with a way back.
class EventView extends StatelessWidget {
  const EventView({
    super.key,
    required this.event,
    this.rollback,
    this.leadsToEntry = true,
  });

  final VaultEvent event;

  /// Takes the whole vault back to before this. Null where this is only about
  /// one entry.
  final VaultRollback? rollback;

  /// Whether a tap on an entry opens it. Not where this was opened from it.
  final bool leadsToEntry;

  @override
  Widget build(BuildContext context) {
    final event = this.event;
    final rollback = this.rollback;
    final words = EventWords.of(context);
    final loc = words.loc;
    final theme = Theme.of(context);
    final only = event.objects.length == 1 ? event.objects.single : null;
    // An import can have added thousands.
    final objects = event is EntriesAdded || event is ObjectsMoved
        ? event.objects
        : const <KdbxObject>[];
    final before = [
      Row(
        spacing: 16,
        children: [
          EventPicture(event: event),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    words.title(event),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(words.detail(event)),
                Text(
                  [
                    dayHeading(context, event.time),
                    formatTime(context, event.time),
                  ].join(Nls.COMMA_SPACE),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      ...switch (event) {
        EntryChanged() => [
          for (final part in event.parts) ...[
            _PartChange(event: event, part: part, words: words),
          ],
        ],
        EntriesAdded() || ObjectsMoved() => const <Widget>[],
        DeletedForGood() => [Text(loc.historyDeletedHint)],
        MasterPasswordChanged() => [
          Text(loc.historyMasterPasswordHint),
        ],
      },
    ];
    final after = [
      if (event is ObjectsMoved) ...[
        _MoveBack(event: event, words: words),
      ],
      if (leadsToEntry && only is KdbxEntry) ...[
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(AppIcons.key),
            label: Text(loc.mailOpenEntry),
            onPressed: () => context.read<AppNavigation>().showEntry(only),
          ),
        ),
      ],
      if (rollback case final rollback? when !rollback.isEmpty) ...[
        const Divider(height: 33),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: const Icon(AppIcons.history),
          title: Text(loc.rollbackAction),
          subtitle: Text(loc.rollbackActionHint),
          trailing: const Icon(AppIcons.chevronRight),
          onTap: () => showRollback(context, rollback),
        ),
      ],
    ];
    // The title says it already if there is only one.
    final listed = only == null ? objects : const <KdbxObject>[];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      itemCount: before.length + listed.length + after.length,
      itemBuilder: (context, index) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SizedBox(
            width: double.infinity,
            child: index < before.length
                ? before[index]
                : index < before.length + listed.length
                ? _ObjectTile(
                    object: listed[index - before.length],
                    leadsToEntry: leadsToEntry,
                  )
                : after[index - before.length - listed.length],
          ),
        ),
      ),
    );
  }
}

class _ObjectTile extends StatelessWidget {
  const _ObjectTile({required this.object, required this.leadsToEntry});

  final KdbxObject object;
  final bool leadsToEntry;

  static String? _userName(KdbxEntry entry) {
    try {
      return entry.getString(KdbxKeyCommon.USER_NAME)?.getText();
    } on FormatException {
      // A protected value is not necessarily valid text.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = EventWords.of(context);
    final object = this.object;
    final detail = switch (object) {
      KdbxEntry() => _userName(object),
      KdbxGroup() => GroupActions.contentsOf(words.loc, object),
      _ => null,
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: switch (object) {
        KdbxEntry() => EntryAvatar(
          vm: EntryViewModel(object, context.read<KdbxBloc>()),
        ),
        KdbxGroup() => SizedBox(width: 40, child: GroupIcon(group: object)),
        _ => null,
      },
      title: Text(GroupActions.nameOf(words.loc, object)),
      subtitle: detail == null || detail.isEmpty ? null : Text(detail),
      onTap: leadsToEntry && object is KdbxEntry
          ? () => context.read<AppNavigation>().showEntry(object)
          : null,
    );
  }
}

/// A value before and after a change.
class _PartChange extends StatelessWidget {
  const _PartChange({
    required this.event,
    required this.part,
    required this.words,
  });

  final EntryChanged event;
  final EntryPart part;
  final EventWords words;

  @override
  Widget build(BuildContext context) {
    final EntryChanged(:entry, :before, :after) = event;
    final loc = words.loc;
    final theme = Theme.of(context);
    final name = words.partName(part);
    final canUseAgain =
        part.isIn(before) && !part.isSame(before, entry) && entry.isInTree;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          // What happened says it already.
          if (event.parts.length > 1) ...[
            Semantics(
              header: true,
              child: Text(name, style: theme.textTheme.titleMedium),
            ),
          ],
          EntryPartBox(
            children: [
              EntryPartValue(
                label: loc.historyBefore,
                entry: entry,
                version: before,
                part: part,
                codeSince: _codeSince(before),
              ),
              EntryPartValue(
                label: part.isIn(after) && part.isSame(after, entry)
                    ? loc.historyAfterCurrent
                    : loc.historyAfter,
                entry: entry,
                version: after,
                part: part,
                codeSince: event.time,
              ),
            ],
          ),
          if (canUseAgain) ...[
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                FilledButton.tonal(
                  onPressed: () => GroupActions.of(
                    context,
                  ).useAgain(entry, before, part, name: name),
                  child: Text(switch (part) {
                    FieldPart(key: KdbxKeyCommon.PASSWORD) =>
                      loc.historyUseOldPassword,
                    CodePart() => loc.historyUseOldCode,
                    PasskeyPart() => loc.historyUseOldPasskey,
                    _ => loc.historyUseOldValue,
                  }),
                ),
                if (part is CodePart || part is PasskeyPart) ...[
                  Text(
                    loc.historyOldKeyHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// When the code in [version] was set up, if the entry still knows.
  DateTime? _codeSince(KdbxEntry version) => part is CodePart
      ? event.entry
            .earlierValues(part)
            .where((value) => part.isSame(value.version, version))
            .firstOrNull
            ?.since
      : null;
}

/// Undoes a move, as long as everything is still where it went.
class _MoveBack extends StatelessWidget {
  const _MoveBack({required this.event, required this.words});

  final ObjectsMoved event;
  final EventWords words;

  @override
  Widget build(BuildContext context) {
    final ObjectsMoved(:from, :to) = event;
    final loc = words.loc;
    final there = [
      for (final object in event.objects) ...[
        if (object.isInTree && object.parent == to) ...[object],
      ],
    ];
    final VoidCallback? onPressed;
    var label = CharConstants.empty;
    if (there.isEmpty) {
      onPressed = null;
    } else if (event.isTrashed) {
      label = loc.restoreFromRecycleBinAction;
      onPressed = () => GroupActions.of(context).restore(there);
    } else if (from != null && from.isInTree && !event.isRestored) {
      label = loc.historyMoveBack(words.groupName(from));
      onPressed = () => GroupActions.of(context).move(there, from);
    } else {
      onPressed = null;
    }
    return onPressed == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                onPressed: onPressed,
                child: Text(label),
              ),
            ),
          );
  }
}
