import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/main.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/passkey_unlock_screen.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/duplicate_uuid_repair.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/ui/widgets/unfinished_save.dart';
import 'package:authpass/ui/widgets/utils/back_button_navigator_delegate.dart';
import 'package:authpass/ui/widgets/utils/nested_page_transitions.dart';
import 'package:authpass/utils/constants.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('main_app_scaffold');

class MainAppScaffold extends StatefulWidget {
  /// Where every way of unlocking a vault leads.
  static MaterialPageRoute<void> route() => AndroidPopupSession.isPasskey
      ? PasskeyUnlockScreen.route()
      : MaterialPageRoute(
          settings: const RouteSettings(name: '/main'),
          builder: (context) => MainAppScaffold(),
        );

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

  /// Creates a route with a new editor for [entry].
  Route<void> open(KdbxEntry entry) {
    _editorKey = GlobalKey();
    return _show(entry);
  }

  /// Creates a route which takes over the editor from another navigator.
  Route<void>? takeOver() {
    final entry = value;
    return entry == null ? null : _show(entry);
  }

  Route<void> _show(KdbxEntry entry) {
    final route = EntryDetailsScreen.route(entry: entry, key: _editorKey);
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

  @override
  void dispose() {
    _openEntry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final systemWideShortcuts = context.select<AppData, bool>(
      (appData) => appData.systemWideShortcuts,
    );
    _logger.finer('size.width: ${mediaQuery.size.width}');
    final Widget scaffold;
    if (mediaQuery.size.width >= Breakpoints.TABLET_WIDTH) {
      scaffold = MainAppTabletScaffold(openEntry: _openEntry);
    } else {
      scaffold = BackButtonNavigatorDelegate(
        observers: [
          AnalyticsNavigatorObserver(Provider.of<Analytics>(context)),
        ],
        onGenerateRoute: null,
        onGenerateInitialRoutes: (navigator, initialRoute) => [
          PasswordList.route(
            onOpen: (context, entry) =>
                Navigator.of(context).push(_openEntry.open(entry)),
          ),
          ?_openEntry.takeOver(),
        ],
      );
    }
    final content = KeyboardHandler(
      systemWideShortcuts: systemWideShortcuts,
      child: scaffold,
    );
    // Unlocking a database lands here, which makes this the first route which
    // can hold a dialog about what opening it turned up - anything pushed
    // during the open goes away with the route stack this replaces.
    return DuplicateUuidWatcher(
      // The autofill picker must not write. The app asks when it is opened.
      child: AndroidPopupSession.isPicker
          ? content
          : UnfinishedSaveWatcher(child: content),
    );
  }
}

class MainAppTabletScaffold extends StatefulWidget {
  const MainAppTabletScaffold({super.key, required this.openEntry});

  final OpenEntry openEntry;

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
    if (openEntry.value == entry || _confirmingDiscard) {
      return;
    }
    // Replacing a route bypasses PopScope. Honor the editor's Back guard
    // for both explicit selections and keyboard or filter highlights.
    final previous = openEntry.route;
    if (previous != null &&
        previous.popDisposition == RoutePopDisposition.doNotPop) {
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
    final panes = Row(
      children: <Widget>[
        SizedBox(
          width: 384,
          child: Navigator(
            key: _listNavigatorKey,
            onGenerateRoute: (settings) {
              assert(settings.name == Navigator.defaultRouteName);
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (context) => ValueListenableBuilder<KdbxEntry?>(
                  valueListenable: widget.openEntry,
                  builder: (context, selected, _) => PasswordList(
                    selectedEntry: selected,
                    onEntrySelected: _selectEntry,
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: Navigator(
            key: _navigatorKey,
            requestFocus: false,
            onGenerateInitialRoutes: (navigator, initialRoute) => [
              MaterialPageRoute<void>(
                settings: RouteSettings(name: initialRoute),
                builder: (context) => EmptyStateInitialRoute(
                  onCreate: () => _selectEntry(
                    context.read<KdbxBloc>().createEntry(),
                    EntrySelectionType.activeOpen,
                  ),
                ),
              ),
              ?widget.openEntry.takeOver(),
            ],
          ),
        ),
      ],
    );
    return NestedBackHandler(
      // Whatever covers the list, like its drawer, closes before the entry.
      navigators: [_listNavigatorKey, _navigatorKey],
      child: NestedPageTransitions(sideBySide: true, child: panes),
    );
  }
}

class EmptyStateInitialRoute extends StatelessWidget {
  const EmptyStateInitialRoute({super.key, required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: Ink(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ...Theme.of(context).brightness == Brightness.light
                  ? [
                      Image.asset(AssetConstants.logoWithText),
                    ]
                  : [
                      const SizedBox(height: 64),
                      Image.asset(AssetConstants.logoIcon),
                      Text(
                        Env.AuthPass,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                      Text(
                        loc.authPassHomeScreenTagline,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 64),
                    ],
              // const Text('Select a password.'),
              const SizedBox(height: 32),
              PrimaryButton(
                onPressed: onCreate,
                child: Text(loc.addNewPasswordButtonLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
