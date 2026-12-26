import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Notices when the user locks the screen, switches to another user or lets
/// the computer sleep.
class SessionWatch {
  SessionWatch({
    required this.system,
    required this.session,
    required this.uid,
    required this.onLocked,
    this.interval = const Duration(seconds: 5),
  });

  @NonNls
  static const _login = 'org.freedesktop.login1';

  // KDE has the first one. Others own that name too, but only to keep the
  // screen on. They don't answer the question below. With several desktops
  // installed, more than one can run, and only one of them knows.
  @NonNls
  static const _screenSavers = [
    'org.freedesktop.ScreenSaver',
    'org.gnome.ScreenSaver',
    'org.cinnamon.ScreenSaver',
    'org.mate.ScreenSaver',
    'org.xfce.ScreenSaver',
  ];

  /// The two buses of D-Bus.
  final DBusClient system;
  final DBusClient session;
  final int uid;

  /// Also called if a bus fails, because locking could go unnoticed then.
  final void Function() onLocked;

  /// How often to ask as well, because a lost connection ends without a notice.
  final Duration interval;

  final _subscriptions = <StreamSubscription<DBusSignal>>[];
  Timer? _timer;
  bool _checking = false;

  /// Fails if there is no way to notice, because access would stay open then.
  Future<void> start() async {
    await _watchLogin().timeout(const Duration(seconds: 10));
    _watchScreenSavers();
    if (await _isLocked().timeout(const Duration(seconds: 10))) {
      onLocked();
    }
    _timer = Timer.periodic(interval, (_) => _check());
  }

  Future<void> stop() async {
    _timer?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
  }

  void _listen<T extends DBusSignal>(
    Stream<T> signals,
    bool Function(T signal) locked,
  ) {
    _subscriptions.add(
      signals.listen((signal) {
        if (locked(signal)) {
          onLocked();
        }
      }, onError: (Object _) => onLocked()),
    );
  }

  @NonNls
  Future<void> _watchLogin() async {
    final manager = DBusRemoteObject(
      system,
      name: _login,
      path: DBusObjectPath('/org/freedesktop/login1'),
    );
    final user = await manager.callMethod(
      '$_login.Manager',
      'GetUser',
      [DBusUint32(uid)],
      replySignature: DBusSignature('o'),
    );
    // Some desktops start programs for the user, not as part of a session.
    // This is the session with the screen in both cases.
    final display =
        await DBusRemoteObject(
          system,
          name: _login,
          path: user.returnValues.single.asObjectPath(),
        ).getProperty(
          '$_login.User',
          'Display',
          signature: DBusSignature('(so)'),
        );
    final path = display.asStruct()[1].asObjectPath();
    if (path.value == '/') {
      throw const FormatException();
    }
    _listen(
      DBusSignalStream(
        system,
        sender: _login,
        interface: '$_login.Manager',
        name: 'PrepareForSleep',
      ),
      (_) => true,
    );
    _listen(
      DBusSignalStream(
        system,
        sender: _login,
        interface: '$_login.Session',
        name: 'Lock',
        path: path,
      ),
      (_) => true,
    );
    _listen(
      DBusRemoteObject(system, name: _login, path: path).propertiesChanged,
      (signal) =>
          signal.changedProperties['LockedHint'] == const DBusBoolean(true) ||
          signal.changedProperties['Active'] == const DBusBoolean(false),
    );
  }

  @NonNls
  void _watchScreenSavers() {
    for (final name in _screenSavers) {
      _listen(
        DBusSignalStream(
          session,
          sender: name,
          interface: name,
          name: 'ActiveChanged',
        ),
        (signal) => signal.values.firstOrNull == const DBusBoolean(true),
      );
    }
  }

  /// Fails if no screen saver answers.
  @NonNls
  Future<bool> _isLocked() async {
    final answers = <bool>[];
    for (final name in _screenSavers) {
      try {
        final reply = await session.callMethod(
          destination: name,
          path: DBusObjectPath('/${name.replaceAll('.', '/')}'),
          interface: name,
          name: 'GetActive',
          replySignature: DBusSignature('b'),
          // Asking must not start the one of another desktop.
          noAutoStart: true,
        );
        answers.add(reply.returnValues.single.asBoolean());
      } on DBusMethodResponseException {
        // Not running, or it can't lock the screen.
      }
    }
    if (answers.isEmpty) {
      throw const FormatException();
    }
    return answers.contains(true);
  }

  Future<void> _check() async {
    if (_checking) {
      return;
    }
    _checking = true;
    try {
      final (locked, watched) = await (
        _isLocked(),
        system.nameHasOwner(_login),
      ).wait.timeout(const Duration(seconds: 5));
      if (locked || !watched) {
        onLocked();
      }
    } on Object {
      onLocked();
    } finally {
      _checking = false;
    }
  }
}
