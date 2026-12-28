import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/widgets/entry_part_value.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

/// Says what happened. Never contains a value of an entry but its title.
class EventWords {
  EventWords.of(BuildContext context)
    : loc = AppLocalizations.of(context),
      _fields = context.watch<CommonFields>(),
      _files = context.watch<OpenedKdbxFiles>();

  final AppLocalizations loc;
  final CommonFields _fields;
  final OpenedKdbxFiles _files;

  /// More names than this would have no room.
  static const _maxNames = 2;

  String partName(EntryPart part) => entryPartName(loc, _fields, part);

  /// The first few of [parts], and how many more there are.
  String partNames(List<EntryPart> parts) {
    final names = parts.take(_maxNames).map(partName).join(Nls.COMMA_SPACE);
    return parts.length > _maxNames
        ? loc.historyPartsMore(names, parts.length - _maxNames)
        : names;
  }

  String groupName(KdbxGroup group) => GroupPlace(group).name(loc, _files);

  /// What this is about.
  String title(VaultEvent event) => switch (event) {
    DeletedForGood(:final count) => loc.historyDeletedCount(count),
    MasterPasswordChanged() => loc.historyMasterPassword,
    VaultEvent(objects: [final only]) => GroupActions.nameOf(loc, only),
    VaultEvent(:final objects) => GroupActions.countOf(loc, objects),
  };

  String detail(VaultEvent event) => switch (event) {
    EntryChanged() => _changed(event),
    EntriesAdded(objects: [_]) => loc.historyNewEntry,
    EntriesAdded() => loc.historyAdded,
    ObjectsMoved(isTrashed: true) => loc.historyTrashed,
    ObjectsMoved(isRestored: true) => loc.historyRestored,
    ObjectsMoved(:final from?, :final to) => loc.historyMoved(
      groupName(from),
      groupName(to),
    ),
    ObjectsMoved(:final to) => loc.historyMovedTo(groupName(to)),
    DeletedForGood() => loc.historyDeleted,
    MasterPasswordChanged() => loc.historyMasterPasswordChanged,
  };

  String _changed(EntryChanged event) {
    final EntryChanged(:parts, :before, :after) = event;
    final names = partNames(parts);
    return !parts.any((part) => part.isIn(before))
        ? loc.historyPartsAdded(names)
        : !parts.any((part) => part.isIn(after))
        ? loc.historyPartsRemoved(names)
        : loc.historyPartsChanged(names);
  }

  /// Whether somebody who searches for [query] may mean [event]. It has to be
  /// folded already.
  bool fits(VaultEvent event, String query) =>
      query.isEmpty ||
      [
        title(event),
        detail(event),
        if (event is EntryChanged) ...[...event.parts.map(partName)],
        if (event.objects.length > 1) ...[
          for (final object in event.objects) ...[
            GroupActions.nameOf(loc, object),
          ],
        ],
      ].any((text) => foldForSorting(text).contains(query));

  static IconData icon(VaultEvent event) => switch (event) {
    EntryChanged() => AppIcons.edit,
    EntriesAdded() => AppIcons.add,
    ObjectsMoved(isTrashed: true) => AppIcons.delete,
    ObjectsMoved(isRestored: true) => AppIcons.restore,
    ObjectsMoved() => AppIcons.moveTo,
    DeletedForGood() => AppIcons.deleteForever,
    MasterPasswordChanged() => AppIcons.key,
  };
}
