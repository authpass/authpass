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

  @override
  Widget build(BuildContext context) {
    return NestedBackHandler(
      navigators: [_navigatorKey],
      child: NestedPageTransitions(
        child: Navigator(
          key: _navigatorKey,
          observers: widget.observers!,
          onGenerateRoute: widget.onGenerateRoute,
          onGenerateInitialRoutes: widget.onGenerateInitialRoutes!,
        ),
      ),
    );
  }
}

/// Hands Back to the first of the nested [navigators] which has something to
/// pop, before the surrounding route can be popped. An open menu comes first.
class NestedBackHandler extends StatefulWidget {
  const NestedBackHandler({
    super.key,
    required this.navigators,
    required this.child,
  });

  final List<GlobalKey<NavigatorState>> navigators;
  final Widget child;

  @override
  State<NestedBackHandler> createState() => _NestedBackHandlerState();
}

class _NestedBackHandlerState extends State<NestedBackHandler> {
  late final _popEntry = _NestedPopEntry(() => widget.navigators);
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
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          if (notification.canHandlePop || _popEntry.value) {
            return false;
          }
          // One of the navigators has nothing to pop, but another one has.
          const NavigationNotification(canHandlePop: true).dispatch(context);
          return true;
        },
        child: widget.child,
      );
}

/// Hands a pop of the surrounding route to a nested navigator for as long as
/// one of them has something to pop.
///
/// [NavigatorPopHandler] does the same, but only knows what the last
/// [NavigationNotification] said. Opening or closing a drawer changes what can
/// be popped without sending one, so this asks the navigators at every pop.
///
/// Android only hands Back to Flutter if the last notification said that there
/// is something to pop. So whoever opens a drawer still has to send one.
class _NestedPopEntry extends PopEntry<Object?>
    implements ValueListenable<bool> {
  _NestedPopEntry(this._navigators);

  final ValueGetter<List<GlobalKey<NavigatorState>>> _navigators;

  /// The navigator which gets the next Back.
  NavigatorState? get _next {
    final navigators = _navigators()
        .map((key) => key.currentState)
        .nonNulls
        .where((navigator) => navigator.canPop());
    return navigators.where(_showsPopup).firstOrNull ?? navigators.firstOrNull;
  }

  /// Whether a menu or dialog is open in [navigator]. It is above everything
  /// else, also above what is open in the other navigators.
  static bool _showsPopup(NavigatorState navigator) {
    Route<Object?>? top;
    // The only way to see the top route. Pops nothing.
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top is PopupRoute;
  }

  @override
  ValueListenable<bool> get canPopNotifier => this;

  /// Whether the surrounding route can be popped.
  @override
  bool get value => _next == null;

  // The value is read at every pop, so nobody has to be told about changes.
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (!didPop) {
      // Unlike pop, this respects a PopScope in the nested route.
      _next?.maybePop(result);
    }
  }
}
