import 'package:flutter/widgets.dart';

import 'chooser.dart';
import 'pairing.dart';
import 'passkey_screen.dart';
import 'passkeys.dart';

/// Whether the Chrome settings cover AuthPass. A request from Chrome moves
/// between the two and puts back what was open before.
class PreviewVisibility extends ValueNotifier<bool> {
  PreviewVisibility(super.value);

  final switchFocus = FocusNode(
    debugLabel: 'Chrome workspace switch', // NON-NLS
  );

  /// The back button of the settings.
  final backFocus = FocusNode(debugLabel: 'Back to AuthPass'); // NON-NLS

  void focusBack() {
    final context = backFocus.context;
    // Not behind an open dialog.
    if (context != null && (ModalRoute.isCurrentOf(context) ?? false)) {
      backFocus.requestFocus();
    }
  }

  bool? _before;
  bool _requested = false;

  /// Another screen covered the request, or closed it.
  bool _left = false;

  AppLifecycleListener? _lifecycle;

  @override
  void dispose() {
    _lifecycle?.dispose();
    switchFocus.dispose();
    backFocus.dispose();
    super.dispose();
  }

  void toggle() => value = !value;

  /// The settings are only open to tell how the last request ended.
  bool _told = false;

  @override
  set value(bool next) {
    if (!next) {
      _told = false;
    }
    super.value = next && !_appLocked;
  }

  /// The settings lie over all of AuthPass, also over its lock. So they close
  /// and can't open while it keeps vaults open behind that.
  set appLocked(bool locked) {
    _appLocked = locked;
    if (locked) {
      value = false;
    }
  }

  bool _appLocked = false;

  /// Opens the settings to tell how a request ended. The next request puts
  /// back what was open before, unless the person left the settings.
  void tell() {
    if (!value) {
      _told = true;
      value = true;
    }
  }

  /// Shows what the current request needs next.
  void _request({required bool settings}) {
    _before ??= value && !_told;
    _told = false;
    _left = false;
    value = _requested = settings;
  }

  /// Ends the current request. Returns whether the person was still at it.
  bool restore() {
    final before = _before;
    _before = null;
    if (before == null || value != _requested) {
      return false;
    }
    value = before;
    return !_left;
  }
}

/// Opens each request from Chrome on top of whatever AuthPass has open, and
/// the Chrome settings when they need to be unlocked first.
void showRequests(
  Demo demo,
  GlobalKey<NavigatorState> navigator,
  PreviewVisibility visible,
) {
  var unlocking = false;
  var ready = false;
  Request? shown;
  Route<void>? route;

  void close() {
    if (route case final open?) {
      visible._left = !open.isCurrent;
      if (open.isActive) {
        open.navigator?.removeRoute(open);
      }
    }
    route = null;
  }

  // The settings can also open while Chrome covers AuthPass. What they tell
  // about the last passkey or login only counts as read once AuthPass is in
  // front, and no request is about to replace them.
  void read() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (visible.value && !demo.busy && (state ?? .resumed) == .resumed) {
      demo.noticeSeen();
    }
  }

  demo.addListener(read);
  visible
    ..addListener(read)
    .._lifecycle = AppLifecycleListener(onResume: read);

  demo.addListener(() {
    final unlock = demo.requestedUnlock;
    // Also come back once the person has opened the paired databases.
    if (unlock && (!unlocking || (demo.ready && !ready))) {
      visible._request(settings: true);
    }
    unlocking = unlock;
    ready = demo.ready;

    // A passkey is asked about before anything has to be unlocked. If somebody
    // has to open a vault for it, the question must not cover the vaults.
    final request =
        demo.locked && (demo.pending is! PasskeyPrompt || demo.requestedUnlock)
        ? null
        : demo.pending;
    if (identical(request, shown)) {
      return;
    }
    close();
    shown = request;
    if (request == null) {
      return;
    }
    visible._request(settings: false);
    final app = navigator.currentState;
    if (app == null) {
      demo.cancel(request);
      return;
    }
    // Without a transition: this answers a click in another window.
    final next = route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: '/chromeRequest'), // NON-NLS
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => request is PasskeyPrompt
          ? PasskeyScreen(demo, request)
          : Chooser(demo, request),
    );
    app.push(next);
  });
}
