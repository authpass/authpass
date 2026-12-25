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
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:provider/provider.dart';

final _logger = Logger('main_app_scaffold');

class MainAppScaffold extends StatelessWidget {
  /// Where every way of unlocking a vault leads.
  static MaterialPageRoute<void> route() => AndroidPopupSession.isPasskey
      ? PasskeyUnlockScreen.route()
      : MaterialPageRoute(
          settings: const RouteSettings(name: '/main'),
          builder: (context) => MainAppScaffold(),
        );

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final systemWideShortcuts = context.select<AppData, bool>(
      (appData) => appData.systemWideShortcuts,
    );
    _logger.finer('size.width: ${mediaQuery.size.width}');
    final Widget scaffold;
    if (mediaQuery.size.width >= Breakpoints.TABLET_WIDTH) {
      scaffold = MainAppTabletScaffold();
    } else {
      scaffold = BackButtonNavigatorDelegate(
        observers: [
          AnalyticsNavigatorObserver(Provider.of<Analytics>(context)),
        ],
        onGenerateRoute: null,
        onGenerateInitialRoutes: (navigator, initialRoute) => [
          PasswordList.route(),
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
  final _selectedEntry = ValueNotifier<KdbxEntry?>(null);
  Route<void>? _editorRoute;
  bool _confirmingDiscard = false;

  @override
  void dispose() {
    _selectedEntry.dispose();
    super.dispose();
  }

  Future<void> _selectEntry(KdbxEntry entry, EntrySelectionType type) async {
    if (_selectedEntry.value == entry || _confirmingDiscard) {
      return;
    }
    // Replacing a route bypasses PopScope. Honor the editor's Back guard
    // for both explicit selections and keyboard or filter highlights.
    final previous = _editorRoute;
    if (previous != null &&
        previous.popDisposition == RoutePopDisposition.doNotPop) {
      _confirmingDiscard = true;
      try {
        final discard = await EntryDetailsScreen.confirmDiscard(context);
        if (!mounted || previous != _editorRoute) {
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

    final route = EntryDetailsScreen.route(entry: entry);
    _editorRoute = route;
    _selectedEntry.value = entry;
    await _navigatorKey.currentState!.pushAndRemoveUntil(
      route,
      (route) => route.isFirst,
    );
    if (mounted && _editorRoute == route) {
      _editorRoute = null;
      _selectedEntry.value = null;
    }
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
                  valueListenable: _selectedEntry,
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
            onGenerateRoute: (settings) {
              assert(settings.name == Navigator.defaultRouteName);
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (context) => EmptyStateInitialRoute(
                  onCreate: () => _selectEntry(
                    context.read<KdbxBloc>().createEntry(),
                    EntrySelectionType.activeOpen,
                  ),
                ),
              );
            },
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
        color: Theme.of(context).cardColor,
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
