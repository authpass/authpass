import 'dart:math' as math;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/main.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/main_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/entry_actions.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/groups/selection_bar.dart';
import 'package:authpass/ui/screens/history/history_screen.dart';
import 'package:authpass/ui/screens/mail/mail_screen.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/request_unlock_screen.dart';
import 'package:authpass/ui/widgets/duplicate_uuid_repair.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/lost_logins.dart';
import 'package:authpass/ui/widgets/no_entry_selected.dart';
import 'package:authpass/ui/widgets/offline_copy.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/storage_access.dart';
import 'package:authpass/ui/widgets/unfinished_save.dart';
import 'package:authpass/ui/widgets/utils/back_button_navigator_delegate.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/ui/widgets/utils/nested_page_transitions.dart';
import 'package:authpass/ui/widgets/vault_changes.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('main_app_scaffold');

class MainAppScaffold extends StatefulWidget {
  /// Where every way of unlocking a vault leads.
  static MaterialPageRoute<void> route() =>
      switch (AndroidPopupSession.unlockRequest) {
        final request? => RequestUnlockScreen.route(request),
        null => MaterialPageRoute(
          settings: const RouteSettings(name: '/main'),
          builder: (context) => MainAppScaffold(),
        ),
      };

  /// Leads to the form of [entry]. Leaves an unsaved edit of another one alone.
  /// The form waits behind whatever else is open, for example an import. Only
  /// menus and dialogs which a tap beside them closes make way.
  static void editEntry(NavigatorState? navigator, KdbxEntry entry) {
    final navigation = AppNavigation.current;
    if (navigation == null || navigation.hasUnsavedEdit?.call() == true) {
      return;
    }
    navigator?.popUntil(
      (route) => route is! PopupRoute || !route.barrierDismissible,
    );
    navigation.showEntry(entry, edit: true);
  }

  @override
  State<MainAppScaffold> createState() => _MainAppScaffoldState();
}

/// The entry which is open in the phone or in the tablet layout.
///
/// Each layout has its own navigators, and turning the device or resizing the
/// window replaces them. The editor has a global key, so that it moves to the
/// new navigator together with its unsaved edit.
class OpenEntry extends ValueNotifier<KdbxEntry?> {
  OpenEntry() : super(null);

  GlobalKey? _editorKey;

  /// Where the editor currently is.
  Route<void>? get route => _route;
  Route<void>? _route;

  bool get hasUnsavedEdit => EntryDetailsScreen.hasUnsavedEdit(_editorKey);

  /// Creates a route with a new editor for [entry].
  Route<void> open(KdbxEntry entry) {
    _editorKey = GlobalKey();
    return _show(
      entry,
      edit: AppNavigation.current?.takeEditing(entry) == true,
    );
  }

  /// Shows the form if [entry] is open already and somebody asked for that.
  bool editIfOpen(KdbxEntry entry) {
    if (value != entry || AppNavigation.current?.takeEditing(entry) != true) {
      return false;
    }
    EntryDetailsScreen.startEditing(_editorKey);
    return true;
  }

  /// Creates a route which takes over the editor from another navigator.
  Route<void>? takeOver() {
    final entry = value;
    return entry == null ? null : _show(entry);
  }

  Route<void> _show(KdbxEntry entry, {bool edit = false}) {
    final route = EntryDetailsScreen.route(
      entry: entry,
      key: _editorKey,
      edit: edit,
    );
    _route = route;
    value = entry;
    // Does not complete for a route which goes away with its navigator.
    route.popped.then((_) {
      if (_route == route) {
        _route = null;
        value = null;
      }
    });
    return route;
  }

  @override
  void dispose() {
    _route = null;
    super.dispose();
  }
}

class _MainAppScaffoldState extends State<MainAppScaffold> {
  final _openEntry = OpenEntry();
  late final _navigation = AppNavigation(
    hasUnsavedEdit: () => _openEntry.hasUnsavedEdit,
  );

  /// Moves the list between the layouts, together with its search.
  final _listKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    AppNavigation.current = _navigation;
  }

  @override
  void dispose() {
    if (AppNavigation.current == _navigation) {
      AppNavigation.current = null;
    }
    _openEntry.dispose();
    _navigation.dispose();
    super.dispose();
  }

  /// A phone shows an entry above everything else. So this leaves the other
  /// sections, or else the entry would seem to belong to them.
  Route<void>? _takeOverOnPhone() {
    final route = _openEntry.takeOver();
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _navigation.showSection(AppSection.entries);
        }
      });
    }
    return route;
  }

  @override
  Widget build(BuildContext context) {
    final systemWideShortcuts = context.select<AppData, bool>(
      (appData) => appData.systemWideShortcuts,
    );
    // Filling a login only needs the list.
    final hasNavigation =
        View.of(context).platformDispatcher.defaultRouteName !=
        nonNls('/autofill');
    final Widget scaffold;
    final layout = MainLayout.of(context);
    if (layout != MainLayout.phone) {
      scaffold = MainAppTabletScaffold(
        openEntry: _openEntry,
        listKey: _listKey,
        layout: layout,
        hasNavigation: hasNavigation,
      );
    } else {
      scaffold = BackButtonNavigatorDelegate(
        observers: [
          AnalyticsNavigatorObserver(Provider.of<Analytics>(context)),
        ],
        onGenerateRoute: null,
        onGenerateInitialRoutes: (navigator, initialRoute) => [
          MaterialPageRoute<void>(
            settings: PasswordList.routeSettings,
            builder: (context) => _PhoneHome(
              hasNavigation: hasNavigation,
              list: PasswordList(
                key: _listKey,
                onEntrySelected: (entry, type) {
                  if (type == EntrySelectionType.activeOpen &&
                      !_openEntry.editIfOpen(entry)) {
                    // Otherwise the keyboard comes back with the list, and
                    // covers the results.
                    FocusManager.instance.primaryFocus?.unfocus();
                    Navigator.of(context).push(_openEntry.open(entry));
                  }
                },
              ),
            ),
          ),
          ?_takeOverOnPhone(),
        ],
      );
    }
    final content = ChangeNotifierProvider.value(
      value: _navigation,
      child: KeyboardHandler(
        systemWideShortcuts: systemWideShortcuts,
        child: _SectionShortcuts(child: scaffold),
      ),
    );
    // Unlocking a database lands here, which makes this the first route which
    // can hold a dialog about what opening it turned up - anything pushed
    // during the open goes away with the route stack this replaces.
    return DuplicateUuidWatcher(
      // The autofill picker must not write. The app asks when it is opened.
      child: AndroidPopupSession.isPicker
          ? content
          : UnfinishedSaveWatcher(
              // Signing in needs the browser, which closes the autofill popup.
              child: AndroidPopupSession.isAutofill
                  ? content
                  : StorageAccessWatcher(
                      child: OfflineCopyWatcher(
                        child: VaultChangesWatcher(
                          child: LostLoginsWatcher(
                            child: hasNavigation
                                ? SetupWatcher(child: content)
                                : content,
                          ),
                        ),
                      ),
                    ),
            ),
    );
  }
}

/// Turns off what the shortcuts do with the list and with the open entry while
/// another section hides both.
class _SectionShortcuts extends StatelessWidget {
  const _SectionShortcuts({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hidden = context.select<AppNavigation, bool>(
      (navigation) => navigation.section != AppSection.entries,
    );
    final nothing = DoNothingAction(consumesKey: false);
    return Actions(
      actions: {
        if (hidden) ...{
          CopyPasswordIntent: CallbackAction<CopyPasswordIntent>(
            onInvoke: (_) => copySelectedText(context),
          ),
          CopyUsernameIntent: nothing,
          CopyTotpIntent: nothing,
          CopyUrlIntent: nothing,
          OpenUrlIntent: nothing,
          EditEntryIntent: nothing,
          GeneratePasswordIntent: nothing,
          MoveUpIntent: nothing,
          MoveDownIntent: nothing,
          RenameGroupIntent: nothing,
          TrashIntent: nothing,
          UndoChangeIntent: nothing,
        },
      },
      child: child,
    );
  }
}

/// Shows the section of the app which was chosen. The [entries] stay as they
/// are meanwhile, with their search and an unsaved edit.
class _Sections extends StatefulWidget {
  const _Sections({required this.layout, required this.entries});

  final MainLayout layout;
  final Widget entries;

  @override
  State<_Sections> createState() => _SectionsState();
}

class _SectionsState extends State<_Sections> {
  final _focusNode = FocusNode(
    debugLabel: nonNls('section'),
    skipTraversal: true,
  );
  AppSection? _section;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final navigation = context.watch<AppNavigation>();
    final signedOut = !hasMail(context);
    final section = signedOut && navigation.section == AppSection.mail
        ? AppSection.entries
        : navigation.section;
    if (signedOut) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          navigation.forgetMail();
        }
      });
    }
    if (_section != null && _section != section) {
      // The focus was in what is hidden now, and shortcuts need one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // A search can have asked for it just now.
        FocusManager.instance.applyFocusChangesIfNeeded();
        if (mounted && !_focusNode.hasFocus) {
          _focusNode.requestFocus();
        }
      });
    }
    _section = section;
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focusNode,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: _section == AppSection.entries,
          maintainState: true,
          child: widget.entries,
        ),
        if (_section == AppSection.history) ...[
          HistoryScreen(layout: widget.layout),
        ],
        if (_section == AppSection.mail) ...[
          MailScreen(layout: widget.layout),
        ],
        if (_section == AppSection.generator) ...[
          // Rotating a phone changes the layout, but must keep the password.
          PasswordGeneratorScreen(
            key: GlobalObjectKey(context.read<AppNavigation>()),
          ),
        ],
        if (_section == AppSection.settings) ...[
          PreferencesScreen(navigation: context.read<AppNavigation>()),
        ],
      ],
    ),
  );
}

/// Everything but the open entry, which covers this.
class _PhoneHome extends StatelessWidget {
  const _PhoneHome({required this.list, required this.hasNavigation});

  final Widget list;
  final bool hasNavigation;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    // The keyboard covers the bar, but the content must end above the keyboard.
    final showBar =
        hasNavigation &&
        // The list has a bar for what is selected instead.
        !(navigation.isSelecting && navigation.section == AppSection.entries) &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        // These cover everything, like an entry.
        !(navigation.section == AppSection.mail &&
            navigation.openMail != null) &&
        !(navigation.section == AppSection.history &&
            navigation.openEvent != null);
    return BackStep(
      enabled: navigation.canGoBack,
      onBack: navigation.back,
      child: Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: showBar,
              child: _Sections(layout: MainLayout.phone, entries: list),
            ),
          ),
          if (showBar) ...[
            // It would also stay clear of the status bar, far above it.
            MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: const BottomNavigation(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Every page hides what was painted before it from screen readers. This limits
/// that to the pages in [child], and not to what is beside them.
class _OwnSemantics extends StatelessWidget {
  const _OwnSemantics({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, explicitChildNodes: true, child: child);
}

/// Beside the list while no entry is open.
class _NothingOpen extends StatelessWidget {
  const _NothingOpen({required this.hasNavigation});

  final bool hasNavigation;

  @override
  Widget build(BuildContext context) {
    final count = context.select<AppNavigation, int>(
      (navigation) => navigation.selection.length,
    );
    return count == 0
        ? NoEntrySelected(hasSetup: hasNavigation)
        : Scaffold(
            body: Center(
              child: Text(
                AppLocalizations.of(context).selectionCount(count),
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
  }
}

class MainAppTabletScaffold extends StatefulWidget {
  const MainAppTabletScaffold({
    super.key,
    required this.openEntry,
    required this.listKey,
    required this.layout,
    required this.hasNavigation,
  });

  final OpenEntry openEntry;
  final GlobalKey listKey;
  final MainLayout layout;
  final bool hasNavigation;

  @override
  _MainAppTabletScaffoldState createState() => _MainAppTabletScaffoldState();
}

/// Workaround for the search text field losing focus when pushing
/// a second route.
/// https://github.com/flutter/flutter/issues/53441
class FocusWorkaroundPageRoute<T> extends MaterialPageRoute<T> {
  FocusWorkaroundPageRoute({
    super.settings,
    required super.builder,
    this.focusNode,
  });

  final FocusNode? focusNode;

  @override
  void install() {
    super.install();
    _logger.fine('focusNode: $focusNode');
    focusNode!.addListener(_changedFocus);
  }

  void _changedFocus() {
    _logger.finest(
      'Changed focus. ${focusNode!.hasFocus} --- isCurrent:$isCurrent',
    );
    if (!focusNode!.hasFocus) {
      focusNode!.requestFocus();
    }
  }

  @override
  TickerFuture didPush() {
    final ret = super.didPush();
    ret.then((value) {
      focusNode!.removeListener(_changedFocus);
    }); // focusNode.requestFocus());
    return ret;
  }
}

class _MainAppTabletScaffoldState extends State<MainAppTabletScaffold> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey();
  final GlobalKey<NavigatorState> _listNavigatorKey = GlobalKey();
  bool _confirmingDiscard = false;

  Future<void> _selectEntry(KdbxEntry entry, EntrySelectionType type) async {
    final openEntry = widget.openEntry;
    if (openEntry.value == entry) {
      openEntry.editIfOpen(entry);
      return;
    }
    if (_confirmingDiscard) {
      // A shortcut can still get here just before the question covers the app.
      if (type == EntrySelectionType.activeOpen) {
        context.read<KdbxBloc>().discardUntouchedNewEntry(entry);
      }
      return;
    }
    // Replacing a route bypasses PopScope. Honor the editor's Back guard
    // for both explicit selections and keyboard or filter highlights.
    final previous = openEntry.route;
    if (openEntry.hasUnsavedEdit) {
      _confirmingDiscard = true;
      try {
        final discard = await EntryDetailsScreen.confirmDiscard(context);
        if (!mounted || previous != openEntry.route) {
          return;
        }
        if (!discard) {
          // The list's Add button creates its blank entry before selection.
          if (type == EntrySelectionType.activeOpen) {
            context.read<KdbxBloc>().discardUntouchedNewEntry(entry);
          }
          return;
        }
      } finally {
        _confirmingDiscard = false;
      }
    }

    await _navigatorKey.currentState!.pushAndRemoveUntil(
      openEntry.open(entry),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final available =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal -
        (widget.hasNavigation ? NavigationSideRail.width : 0);
    final panes = Row(
      children: <Widget>[
        SizedBox(
          // At most half on a phone held sideways.
          width: math.min(384, available / 2),
          child: _OwnSemantics(
            child: Navigator(
              key: _listNavigatorKey,
              onGenerateRoute: (settings) {
                assert(settings.name == Navigator.defaultRouteName);
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (context) => ValueListenableBuilder<KdbxEntry?>(
                    valueListenable: widget.openEntry,
                    builder: (context, selected, _) => PasswordList(
                      key: widget.listKey,
                      layout: widget.layout,
                      selectedEntry: selected,
                      onEntrySelected: _selectEntry,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: _OwnSemantics(
            child: Navigator(
              key: _navigatorKey,
              requestFocus: false,
              onGenerateInitialRoutes: (navigator, initialRoute) => [
                MaterialPageRoute<void>(
                  settings: RouteSettings(name: initialRoute),
                  builder: (context) => _NothingOpen(
                    hasNavigation: widget.hasNavigation,
                  ),
                ),
                ?widget.openEntry.takeOver(),
              ],
            ),
          ),
        ),
      ],
    );
    final theme = Theme.of(context);
    final content = NestedBackHandler(
      // The entry closes first, then the search ends. Another section hides
      // both, so Back has to leave that one.
      navigators: [
        if (navigation.section == AppSection.entries) ...[
          _navigatorKey,
          _listNavigatorKey,
        ],
      ],
      child: BackStep(
        enabled: navigation.canGoBack,
        onBack: navigation.back,
        child: Row(
          children: [
            if (widget.hasNavigation) ...[
              switch (widget.layout) {
                MainLayout.panel => const NavigationSidePanel(),
                _ => const NavigationSideRail(),
              },
            ],
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft:
                    widget.hasNavigation &&
                    Directionality.of(context) == TextDirection.ltr,
                removeRight:
                    widget.hasNavigation &&
                    Directionality.of(context) == TextDirection.rtl,
                child: _Sections(
                  layout: widget.layout,
                  entries: NestedPageTransitions(
                    sideBySide: true,
                    child: panes,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final keyboard =
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.viewPaddingOf(context).bottom;
    final isSelecting =
        navigation.isSelecting && navigation.section == AppSection.entries;
    // One for both columns, as a message would show up in each of them
    // otherwise.
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          behavior: SnackBarBehavior.floating,
          width: 480,
          // Above the keyboard, and above the buttons for what is selected.
          insetPadding: EdgeInsets.only(
            top: 5,
            bottom:
                10 + math.max(keyboard, isSelecting ? SelectionBar.height : 0),
          ),
        ),
      ),
      child: Scaffold(
        // The columns make room for the keyboard on their own.
        resizeToAvoidBottomInset: false,
        body: Theme(data: theme, child: content),
      ),
    );
  }
}
