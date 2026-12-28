import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/history/event_words.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The events by day, the last one first.
class EventList extends StatelessWidget {
  const EventList({
    super.key,
    required this.history,
    required this.events,
    this.selected,
    this.ofOneEntry = false,
    required this.onOpen,
  });

  final VaultHistory history;
  final List<VaultEvent> events;

  /// The [VaultEvent.id] of the one which is open beside this.
  final Object? selected;

  /// Whether everything here happened to the same entry, whose title is above
  /// this already.
  final bool ofOneEntry;
  final ValueChanged<VaultEvent> onOpen;

  @override
  Widget build(BuildContext context) {
    final words = EventWords.of(context);
    final theme = Theme.of(context);
    final max = history.maxVersions;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
      itemCount: events.length + 1,
      itemBuilder: (context, index) {
        if (index == events.length) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 0),
            child: Text(
              max == null
                  ? words.loc.historyEnd
                  : words.loc.historyEndVersions(max),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final event = events[index];
        final day = dayHeading(context, event.time);
        final tile = _EventTile(
          event: event,
          words: words,
          ofOneEntry: ofOneEntry,
          isSelected: event.id == selected,
          onTap: () => onOpen(event),
        );
        return index > 0 && dayHeading(context, events[index - 1].time) == day
            ? tile
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
                    child: Semantics(
                      header: true,
                      child: Text(
                        day,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  tile,
                ],
              );
      },
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.words,
    required this.ofOneEntry,
    required this.isSelected,
    required this.onTap,
  });

  final VaultEvent event;
  final EventWords words;
  final bool ofOneEntry;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final faint = isSelected
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    return ListTile(
      selected: isSelected,
      selectedColor: colors.onPrimaryContainer,
      selectedTileColor: colors.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: EventPicture(
        event: event,
        ofOneEntry: ofOneEntry,
        isSelected: isSelected,
      ),
      title: ofOneEntry
          ? Text(words.detail(event))
          : Text(
              words.title(event),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
      subtitle: ofOneEntry
          ? null
          : Text(
              words.detail(event),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: faint),
            ),
      trailing: Text(
        formatTime(context, event.time),
        style: theme.textTheme.bodySmall?.copyWith(color: faint),
      ),
      onTap: onTap,
    );
  }
}

/// The picture of an entry, with a small mark for what happened to it.
class EventPicture extends StatelessWidget {
  const EventPicture({
    super.key,
    required this.event,
    this.ofOneEntry = false,
    this.isSelected = false,
  });

  final VaultEvent event;

  /// Whether the picture of the entry would always be the same.
  final bool ofOneEntry;
  final bool isSelected;

  static const _size = 40.0;

  @override
  Widget build(BuildContext context) {
    final icon = EventWords.icon(event);
    final only = event.objects.length == 1 ? event.objects.single : null;
    if (only == null || ofOneEntry) {
      return SizedBox(
        // As wide as with the mark.
        width: _size + 4,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          heightFactor: 1,
          child: _tile(context, Icon(icon, size: 22)),
        ),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: _size + 4,
        child: Stack(
          children: [
            switch (only) {
              KdbxEntry() => EntryAvatar(
                vm: EntryViewModel(only, context.read<KdbxBloc>()),
                isSelected: isSelected,
              ),
              KdbxGroup() => _tile(context, GroupIcon(group: only)),
              _ => const SizedBox.shrink(),
            },
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                  border: Border.all(
                    width: 1.5,
                    color: isSelected
                        ? colors.primaryContainer
                        : colors.surface,
                  ),
                ),
                child: Icon(icon, size: 12, color: colors.onPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, Widget child) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: _size,
      height: _size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isSelected ? colors.surface : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(_size * 0.27),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: colors.onSurfaceVariant),
        child: child,
      ),
    );
  }
}
