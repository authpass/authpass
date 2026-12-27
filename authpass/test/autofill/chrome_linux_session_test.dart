@Timeout(Duration(seconds: 15))
library;

import 'dart:async';
import 'dart:io';

import 'package:authpass/browser/linux/session.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';

const _login = 'org.freedesktop.login1';
final _sessionPath = DBusObjectPath('/org/freedesktop/login1/session/_32');

/// Stands for a program that hangs: the question stays without an answer.
class _Never extends DBusBoolean {
  const _Never() : super(false);
}

class _Object extends DBusObject {
  _Object(super.path, this.answers);

  final Map<String, DBusValue> answers;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    final answer = answers[call.name];
    if (answer is _Never) {
      return Completer<DBusMethodResponse>().future;
    }
    return answer == null
        ? DBusMethodErrorResponse.unknownMethod()
        : DBusMethodSuccessResponse([answer]);
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async =>
      DBusGetPropertyResponse(answers[name]!);
}

void main() {
  late Directory folder;
  late DBusServer server;
  late DBusAddress address;
  late DBusClient desktop;
  late DBusClient app;
  late _Object session;
  late int locks;
  SessionWatch? watch;

  // The package finds out the user only on Linux.
  DBusClient connect() => DBusClient(
    address,
    authClient: DBusAuthClient(uid: '1000', requestUnixFd: false),
  );

  // One bus plays both.
  setUp(() async {
    folder = Directory.systemTemp.createTempSync('bus');
    server = DBusServer();
    address = await server.listenAddress(DBusAddress.unix(dir: folder));
    desktop = connect();
    app = connect();
    locks = 0;
    final user = DBusObjectPath('/org/freedesktop/login1/user/_1000');
    session = _Object(_sessionPath, {});
    await desktop.requestName(_login);
    for (final object in [
      _Object(DBusObjectPath('/org/freedesktop/login1'), {'GetUser': user}),
      _Object(user, {
        'Display': DBusStruct([const DBusString('2'), _sessionPath]),
      }),
      session,
    ]) {
      await desktop.registerObject(object);
    }
  });

  tearDown(() async {
    await watch?.stop();
    watch = null;
    await app.close();
    await desktop.close();
    await server.close();
    folder.deleteSync(recursive: true);
  });

  Future<_Object> screenSaver(String name, {bool? locked}) async {
    final object = _Object(DBusObjectPath('/${name.replaceAll('.', '/')}'), {
      if (locked != null) ...{
        'GetActive': DBusBoolean(locked),
      },
    });
    await desktop.requestName(name);
    await desktop.registerObject(object);
    return object;
  }

  // Signals arrive in order, so a later answer means that they are here.
  Future<void> settle() async {
    await desktop.ping();
    await app.ping();
    await pumpEventQueue();
  }

  Future<void> start({Duration interval = const Duration(hours: 1)}) async {
    final started = SessionWatch(
      system: app,
      session: app,
      uid: 1000,
      onLocked: () => locks++,
      interval: interval,
    );
    watch = started;
    await started.start();
    // Until it listens to the signals.
    await settle();
  }

  Future<void> waitForLock() async {
    final waited = Stopwatch()..start();
    while (locks == 0 && waited.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(locks, isPositive);
  }

  test('needs a desktop that says whether the screen is locked', () async {
    await expectLater(start(), throwsFormatException);
    // Only keeps the screen on, like some tools for Sway.
    await screenSaver('org.freedesktop.ScreenSaver');
    await expectLater(start(), throwsFormatException);
  });

  for (final name in [
    'org.freedesktop.ScreenSaver',
    'org.gnome.ScreenSaver',
    'org.cinnamon.ScreenSaver',
    'org.mate.ScreenSaver',
    'org.xfce.ScreenSaver',
  ]) {
    test('notices the lock of $name', () async {
      final saver = await screenSaver(name, locked: false);
      await start();
      await saver.emitSignal(name, 'ActiveChanged', [const DBusBoolean(false)]);
      await settle();
      expect(locks, 0);
      await saver.emitSignal(name, 'ActiveChanged', [const DBusBoolean(true)]);
      await settle();
      expect(locks, 1);
    });
  }

  test('asks the desktop that answers', () async {
    await screenSaver('org.freedesktop.ScreenSaver');
    final saver = await screenSaver('org.gnome.ScreenSaver', locked: false);
    await start();
    await saver.emitSignal('org.gnome.ScreenSaver', 'ActiveChanged', [
      const DBusBoolean(true),
    ]);
    await settle();
    expect(locks, 1);
  });

  // With MATE and Xfce installed, both can run.
  test('asks every desktop that answers', () async {
    await screenSaver('org.mate.ScreenSaver', locked: false);
    final saver = await screenSaver('org.xfce.ScreenSaver', locked: false);
    await start(interval: const Duration(milliseconds: 20));
    await saver.emitSignal('org.xfce.ScreenSaver', 'ActiveChanged', [
      const DBusBoolean(true),
    ]);
    await settle();
    expect(locks, 1);
    locks = 0;
    saver.answers['GetActive'] = const DBusBoolean(true);
    await waitForLock();
  });

  test('notices sleep, a request to lock and another user', () async {
    await screenSaver('org.gnome.ScreenSaver', locked: false);
    await start();
    await desktop.emitSignal(
      path: DBusObjectPath('/org/freedesktop/login1'),
      interface: '$_login.Manager',
      name: 'PrepareForSleep',
      values: [const DBusBoolean(true)],
    );
    await settle();
    expect(locks, 1);
    await session.emitSignal('$_login.Session', 'Lock');
    await settle();
    expect(locks, 2);
    Future<void> changed(String name, bool value) =>
        session.emitPropertiesChanged(
          '$_login.Session',
          changedProperties: {name: DBusBoolean(value)},
        );
    await changed('Active', true);
    await changed('LockedHint', false);
    await settle();
    expect(locks, 2);
    await changed('Active', false);
    await settle();
    expect(locks, 3);
    await changed('LockedHint', true);
    await settle();
    expect(locks, 4);
  });

  test('ignores other programs that claim to be the system', () async {
    await screenSaver('org.gnome.ScreenSaver', locked: false);
    await start();
    final other = connect();
    addTearDown(other.close);
    await other.emitSignal(
      path: DBusObjectPath('/org/freedesktop/login1'),
      interface: '$_login.Manager',
      name: 'PrepareForSleep',
      values: [const DBusBoolean(true)],
    );
    await other.ping();
    await settle();
    expect(locks, 0);
  });

  test('locks if it missed the signal', () async {
    final saver = await screenSaver('org.gnome.ScreenSaver', locked: false);
    await start(interval: const Duration(milliseconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(locks, 0);
    saver.answers['GetActive'] = const DBusBoolean(true);
    await waitForLock();
  });

  // Takes the five seconds that a check waits for its answers.
  test('locks if a screen saver stops answering', () async {
    await screenSaver('org.gnome.ScreenSaver', locked: false);
    final saver = await screenSaver('org.xfce.ScreenSaver', locked: false);
    await start(interval: const Duration(milliseconds: 20));
    expect(locks, 0);
    saver.answers['GetActive'] = const _Never();
    await waitForLock();
  });

  test('locks if the desktop or the connection is gone', () async {
    await screenSaver('org.gnome.ScreenSaver', locked: false);
    await start(interval: const Duration(milliseconds: 20));
    await desktop.close();
    await waitForLock();
    locks = 0;
    await server.close();
    await waitForLock();
  });
}
