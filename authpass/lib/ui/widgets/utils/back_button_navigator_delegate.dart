import 'package:authpass/ui/widgets/utils/nested_page_transitions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Wraps a navigator to send pop signals from the parent navigator to the child navigator.
class BackButtonNavigatorDelegate extends StatefulWidget {
  const BackButtonNavigatorDelegate({
    super.key,
    this.observers,
    required this.onGenerateRoute,
    this.onGenerateInitialRoutes,
  });

  /// A list of observers for this navigator.
  final List<NavigatorObserver>? observers;

  /// Called to generate a route for a given [RouteSettings].
  final RouteFactory? onGenerateRoute;

  final RouteListFactory? onGenerateInitialRoutes;

  @override
  _BackButtonNavigatorDelegateState createState() =>
      _BackButtonNavigatorDelegateState();
}

class _BackButtonNavigatorDelegateState
    extends State<BackButtonNavigatorDelegate> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final _popEntry = _NestedPopEntry(_navigatorKey);
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      _route?.unregisterPopEntry(_popEntry);
      _route = route;
      _route?.registerPopEntry(_popEntry);
    }
  }

  @override
  void dispose() {
    _route?.unregisterPopEntry(_popEntry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NestedPageTransitions(
      child: Navigator(
        key: _navigatorKey,
        observers: widget.observers!,
        onGenerateRoute: widget.onGenerateRoute,
        onGenerateInitialRoutes: widget.onGenerateInitialRoutes!,
      ),
    );
  }
}

/// Hands a pop of the surrounding route to the nested navigator for as long as
/// that has something to pop.
///
/// [NavigatorPopHandler] does the same, but only knows what the last
/// [NavigationNotification] said. Opening or closing a drawer changes what can
/// be popped without sending one, so this asks the navigator at every pop.
///
/// Android only hands Back to Flutter if the last notification said that there
/// is something to pop. So whoever opens a drawer still has to send one.
class _NestedPopEntry extends PopEntry<Object?>
    implements ValueListenable<bool> {
  _NestedPopEntry(this._navigatorKey);

  final GlobalKey<NavigatorState> _navigatorKey;

  @override
  ValueListenable<bool> get canPopNotifier => this;

  /// Whether the surrounding route can be popped.
  @override
  bool get value => !(_navigatorKey.currentState?.canPop() ?? false);

  // The value is read at every pop, so nobody has to be told about changes.
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) {
      // Unlike pop, this respects a PopScope in the nested route.
      _navigatorKey.currentState?.maybePop(result);
    }
  }
}
