import 'dart:async';
import 'dart:math' as math;

import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/bloc/kdbx/vault_rollback.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/history/event_list.dart';
import 'package:authpass/ui/screens/history/event_view.dart';
import 'package:authpass/ui/screens/history/event_words.dart';
import 'package:authpass/ui/widgets/savefile/save_changed_files.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

/// Reads the history again whenever the vault changes.
class _HistoryBuilder extends StatefulWidget {
  const _HistoryBuilder({
    super.key,
    required this.file,
    required this.builder,
  });

  final KdbxFile file;
  final Widget Function(BuildContext context, VaultHistory history) builder;

  @override
  State<_HistoryBuilder> createState() => _HistoryBuilderState();
}

class _HistoryBuilderState extends State<_HistoryBuilder> {
  /// Null if the vault changed since it was read. Taking a vault back changes
  /// many entries at once, and reading all of them each time takes too long.
  VaultHistory? _history;
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // It changes without a new file when another device changed the vault.
    context.watch<OpenedKdbxFiles>();
    _history = null;
  }

  @override
  void didUpdateWidget(_HistoryBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file != widget.file) {
      _changes?.cancel();
      _listen();
      _history = null;
    }
  }

  void _listen() {
    _changes = widget.file.dirtyObjectsChanged.listen(
      (_) => setState(() => _history = null),
    );
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      context.watch<OpenedKdbxFiles>().isOpen(widget.file)
      ? widget.builder(context, _history ??= VaultHistory.of(widget.file))
      // This page can still be there for a moment after the vault was locked.
      : const SizedBox.shrink();
}

class _SaveButton extends StatelessWidget {
  const _SaveButton();

  @override
  Widget build(BuildContext context) {
    final files = context.watch<OpenedKdbxFiles>().entries;
    return StreamBuilder<void>(
      stream: Rx.merge(
        files.map((file) => file.value.kdbxFile.dirtyObjectsChanged),
      ),
      builder: (context, _) =>
          files.any(
            (file) =>
                file.key.supportsWrite && file.value.kdbxFile.hasChangesToSave,
          )
          ? IconButton(
              icon: const Icon(AppIcons.save),
              tooltip: AppLocalizations.of(context).saveButtonLabel,
              onPressed: () => saveChangedFiles(context),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// What happened in a vault, as a section of the main screen.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.layout});

  final MainLayout layout;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final vault = navigation.historyVault;
    final file = vault == null
        ? null
        : context.watch<OpenedKdbxFiles>()[vault]?.kdbxFile;
    if (file == null) {
      // It was closed meanwhile.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && navigation.section == AppSection.history) {
          navigation.showSection(AppSection.entries);
        }
      });
      return const SizedBox.shrink();
    }
    return _HistoryBuilder(
      key: ObjectKey(file),
      file: file,
      builder: (context, history) => _build(context, navigation, history),
    );
  }

  Widget _build(
    BuildContext context,
    AppNavigation navigation,
    VaultHistory history,
  ) {
    final loc = AppLocalizations.of(context);
    final event = history.events
        .where((event) => event.id == navigation.openEvent)
        .firstOrNull;
    if (event == null && navigation.openEvent != null) {
      // Undoing something can remove it from the history.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          navigation.setOpenEvent(null);
        }
      });
    }
    final list = _HistoryList(layout: layout, history: history);
    final view = event == null
        ? null
        : EventView(
            key: ValueKey(event.id),
            event: event,
            rollback: VaultRollback.of(history.file, event.start),
          );
    if (layout == MainLayout.phone) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Visibility(
            visible: view == null,
            maintainState: true,
            child: list,
          ),
          if (view != null) ...[
            Scaffold(
              appBar: AppBar(
                leading: BackButton(onPressed: navigation.back),
                actions: const [_SaveButton()],
              ),
              body: view,
            ),
          ],
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              // Like the list of entries.
              width: math.min(384, constraints.maxWidth / 2),
              child: list,
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: SafeArea(
                minimum: const EdgeInsets.only(top: 24),
                child:
                    view ??
                    Center(
                      child: Text(
                        loc.historyChoose,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryList extends StatefulWidget {
  const _HistoryList({required this.layout, required this.history});

  final MainLayout layout;
  final VaultHistory history;

  @override
  State<_HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<_HistoryList> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = EventWords.of(context);
    final loc = words.loc;
    final theme = Theme.of(context);
    final navigation = context.read<AppNavigation>();
    final all = widget.history.events;
    final query = foldForSorting(_search.text.trim());
    final events = [
      for (final event in all) ...[
        if (words.fits(event, query)) ...[event],
      ],
    ];
    final title = Text(
      loc.historyTitle,
      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final showsTree = widget.layout == MainLayout.panel;
    final searchHeight = MediaQuery.textScalerOf(context).scale(24) + 24;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: false,
        titleSpacing: 8,
        scrolledUnderElevation: 0,
        title: showsTree
            ? Padding(padding: const EdgeInsets.all(8), child: title)
            : PlaceTitle(
                title: title,
                tooltip: loc.placesShow,
                onTap: () => showPlaces(context),
              ),
        actions: const [_SaveButton(), SizedBox(width: 4)],
        bottom: all.isEmpty
            ? null
            : PreferredSize(
                preferredSize: Size.fromHeight(math.max(48, searchHeight) + 8),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      hintText: loc.historySearch,
                      hintMaxLines: 1,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: const Icon(AppIcons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(AppIcons.close, size: 20),
                              tooltip: loc.searchClear,
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                ),
              ),
      ),
      body: events.isEmpty
          ? _Nothing(all.isEmpty ? loc.historyEmpty : loc.historyNothingFound)
          : EventList(
              history: widget.history,
              events: events,
              selected: widget.layout == MainLayout.phone
                  ? null
                  : navigation.openEvent,
              onOpen: (event) => navigation.setOpenEvent(event.id),
            ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

/// What happened to one entry. Opens above it.
class EntryHistoryScreen extends StatelessWidget {
  const EntryHistoryScreen({super.key, required this.entry});

  final KdbxEntry entry;

  static Route<void> route(KdbxEntry entry) => MaterialPageRoute(
    settings: const RouteSettings(name: '/entry/history'),
    builder: (context) => EntryHistoryScreen(entry: entry),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(GroupActions.nameOf(loc, entry)),
        actions: const [_SaveButton()],
      ),
      body: _HistoryBuilder(
        file: entry.file,
        builder: (context, history) {
          final events = history.about(entry);
          return events.isEmpty
              ? _Nothing(loc.historyEmpty)
              : EventList(
                  history: history,
                  events: events,
                  ofOneEntry: true,
                  onOpen: (event) => Navigator.of(context).push(
                    _EntryEventScreen.route(entry, event.id),
                  ),
                );
        },
      ),
    );
  }
}

class _EntryEventScreen extends StatelessWidget {
  const _EntryEventScreen({required this.entry, required this.id});

  final KdbxEntry entry;
  final Object id;

  static Route<void> route(KdbxEntry entry, Object id) => MaterialPageRoute(
    settings: const RouteSettings(name: '/entry/history/change'),
    builder: (context) => _EntryEventScreen(entry: entry, id: id),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: const [_SaveButton()]),
    body: _HistoryBuilder(
      file: entry.file,
      builder: (context, history) {
        final event = history
            .about(entry)
            .where((event) => event.id == id)
            .firstOrNull;
        return event == null
            ? _Nothing(AppLocalizations.of(context).historyEmpty)
            : EventView(event: event, leadsToEntry: false);
      },
    ),
  );
}
