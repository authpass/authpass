import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import '../util/kdbx3_fixture.dart';
import '../util/kdbx4_upgrade_util.dart';

void main() {
  const site = 'https://shop.example.net';
  const app = 'app.fixture.login';
  late Uint8List original;
  late UpgradeHarness harness;
  late LoginWriter writer;

  setUpAll(() async {
    original = await createKdbx3Fixture();
  });

  setUp(() async {
    harness = await UpgradeHarness.open(original);
    writer = LoginWriter(harness.bloc);
  });

  tearDown(() => harness.bloc.dispose());

  AndroidAutofillRequest website([String host = 'shop.example.net']) =>
      AndroidAutofillRequest.fromMetadata({
        'requester': 'com.android.chrome',
        'webDomains': [
          {'scheme': 'https', 'domain': host},
        ],
        'trustedBrowser': true,
        'webTargetsCovered': true,
      });

  AndroidAutofillRequest fromApp([String? name = 'Fixture']) =>
      AndroidAutofillRequest.fromMetadata({
        'requester': app,
        'webDomains': <Object>[],
        'appName': name,
      });

  TypedLogin typed({
    AndroidAutofillRequest? request,
    String username = 'anna',
    String password = 'typed',
  }) => TypedLogin(
    request: request ?? website(),
    username: username,
    password: password,
  );

  String? text(KdbxEntry entry, KdbxKey key) => entry.getString(key)?.getText();

  Future<List<KdbxEntry>> stored([String url = site]) async =>
      (await harness.readStored()).body.rootGroup
          .getAllEntries()
          .where((entry) => text(entry, KdbxKeyCommon.URL) == url)
          .toList();

  String vault() => writer.id(harness.file);

  Future<LoginAnswer> save([TypedLogin? login]) =>
      writer.save(login ?? typed(), vault: vault());

  /// Changes the stored file, as another device would.
  Future<void> elsewhere(void Function(KdbxFile file) change) async {
    final file = await harness.readStored();
    change(file);
    harness.source.changeElsewhere(await file.save());
  }

  Matcher failed(SavedEntryProblem problem) =>
      isA<LoginFailed>().having((e) => e.problem, 'problem', problem);

  String handleOf(LoginAnswer answer) =>
      (answer as LoginIsKnown).entries.single.handle;

  test(
    'browser update requires a paired vault, exact HTTPS origin and account',
    () async {
      TypedLogin fromPage(
        String origin, {
        String username = 'anna',
        String? current,
      }) => TypedLogin.browser(
        origin: origin,
        username: username,
        password: 'updated',
        current: current,
      );
      expect(await save(), isA<LoginIsSaved>());
      for (final other in [
        'https://www.shop.example.net',
        'https://shop.example.net:8443',
        'https://example.net',
      ]) {
        expect(writer.check(fromPage(other)), isA<LoginIsNew>());
      }
      expect(
        writer.check(fromPage(site, username: ' anna ')),
        isA<LoginIsNew>(),
      );
      final otherVault = LoginWriter(harness.bloc, within: {});
      expect(otherVault.vaults(), isEmpty);
      expect(otherVault.check(fromPage(site)), isA<LoginIsNew>());
      final unknown = fromPage(site, username: '', current: 'different');
      expect(writer.check(unknown), isA<LoginIsNew>());
      expect(await save(unknown), isA<LoginIsRefused>());
      final login = fromPage(site, username: '', current: 'typed');
      final handle = handleOf(writer.check(login));
      expect(await writer.update(login, handle: handle), isA<LoginIsSaved>());
      final changed = (await stored()).single;
      expect(text(changed, KdbxKeyCommon.PASSWORD), 'updated');
      expect(text(changed.history.last, KdbxKeyCommon.PASSWORD), 'typed');
      expect(await writer.undo(), isNull);
      expect(text((await stored()).single, KdbxKeyCommon.PASSWORD), 'typed');
    },
  );

  test(
    'a cancelled browser request cannot save after loading the vault',
    () async {
      writer = LoginWriter(
        harness.bloc,
        within: {harness.file},
        proceed: () => false,
      );
      final login = TypedLogin.browser(
        origin: site,
        username: 'anna',
        password: 'typed',
      );
      expect(await save(login), isA<LoginIsRefused>());
      expect(await stored(), isEmpty);
    },
  );

  test('saves what was typed for a website', () async {
    const password = '  päss wörd\u200b ';
    expect(writer.vaults(), [harness.file]);
    final login = typed(username: ' an\u202ena ', password: password);
    expect(writer.check(login), isA<LoginIsNew>());
    expect(await save(login), isA<LoginIsSaved>());
    final entry = (await stored()).single;
    expect(text(entry, KdbxKeyCommon.TITLE), 'shop.example.net');
    expect(text(entry, KdbxKeyCommon.USER_NAME), 'anna');
    // Nobody could sign in with a corrected password.
    expect(text(entry, KdbxKeyCommon.PASSWORD), password);
    expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    expect(harness.file.isDirty, isFalse);
    expect(writer.check(login), isA<LoginIsSame>());
  });

  test('names a login after the app', () async {
    for (final (name, title) in [
      ('Fixture', 'Fixture'),
      ('Fix/ture @ Home', 'Fix ture Home'),
      ('\u202e', app),
      (null, app),
      ('😀' * 40, '${'😀' * 23}…'),
    ]) {
      final request = fromApp(name);
      expect(request.newTitle, title);
      expect(AndroidAutofillRequest.canShowTitle(title), isTrue);
    }
    expect(await save(typed(request: fromApp())), isA<LoginIsSaved>());
    final entry = (await stored('androidapp://$app')).single;
    expect(text(entry, KdbxKeyCommon.TITLE), 'Fixture');
  });

  test('is suggested for the same form afterwards', () async {
    for (final request in [
      website(),
      website('${'long.' * 12}example.net'),
      fromApp('A/B'),
    ]) {
      await save(typed(request: request));
      final entry = harness.file.body.rootGroup.getAllEntries().singleWhere(
        request.matchesPreview,
      );
      expect(
        AndroidAutofillRequest.canSuggest(entry, AndroidFillFields.login),
        isTrue,
      );
      expect(
        AndroidAutofillRequest.canShowTitle(
          text(entry, KdbxKeyCommon.TITLE)!,
        ),
        isTrue,
      );
    }
  });

  test('refuses a website that Android did not vouch for', () async {
    for (final change in [
      {'trustedBrowser': false},
      {'webTargetsCovered': false},
      {
        'webDomains': [
          {'scheme': 'http', 'domain': 'shop.example.net'},
        ],
      },
      {
        'webDomains': [
          {'domain': 'shop.example.net'},
        ],
      },
    ]) {
      final request = AndroidAutofillRequest.fromMetadata({
        'requester': 'com.android.chrome',
        'webDomains': [
          {'scheme': 'https', 'domain': 'shop.example.net'},
        ],
        'trustedBrowser': true,
        'webTargetsCovered': true,
        ...change,
      });
      // Known before anybody is asked.
      expect(writer.check(typed(request: request)), isA<LoginIsRefused>());
      expect(await save(typed(request: request)), isA<LoginIsRefused>());
    }
    expect(
      await save(typed(password: '')),
      failed(SavedEntryProblem.failed),
    );
    expect(harness.source.written, isEmpty);
  });

  group('a known account', () {
    KdbxEntry entry() => harness.entry('shop.example.net');

    setUp(() async {
      await save(typed(password: 'old'));
      harness.source.written.clear();
    });

    test('is the same website or app and username', () async {
      expect(writer.check(typed()), isA<LoginIsKnown>());
      expect(writer.check(typed(password: 'old')), isA<LoginIsSame>());
      expect(writer.check(typed(username: ' anna')), isA<LoginIsKnown>());
      for (final other in [
        typed(username: 'Anna'),
        typed(username: ''),
        typed(request: website('example.net')),
        typed(request: website('www.shop.example.net')),
        typed(request: fromApp()),
      ]) {
        expect(writer.check(other), isA<LoginIsNew>());
      }
    });

    test('can be saved without the scheme', () async {
      entry().setString(KdbxKeyCommon.URL, PlainValue('shop.example.net'));
      expect(writer.check(typed()), isA<LoginIsKnown>());
      entry().setString(KdbxKeyCommon.URL, PlainValue('shop.example.net:8443'));
      expect(writer.check(typed()), isA<LoginIsNew>());
      entry().setString(
        KdbxKeyCommon.URL,
        PlainValue('http://shop.example.net'),
      );
      expect(writer.check(typed()), isA<LoginIsNew>());
    });

    test('does not count in the recycle bin', () {
      harness.file.deleteEntry(entry());
      expect(writer.check(typed()), isA<LoginIsNew>());
    });

    test('shows no protected title', () {
      entry()
        ..setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('secret'))
        ..setString(KdbxKeyCommon.USER_NAME, ProtectedValue.fromString('anna'));
      final known = writer.check(typed()) as LoginIsKnown;
      expect(known.entries.single.title, '');
      expect(known.entries.single.username, '');
    });

    test('gets the new password after a question', () async {
      final answer = writer.check(typed());
      final known = (answer as LoginIsKnown).entries.single;
      expect(known.title, 'shop.example.net');
      expect(known.username, 'anna');
      expect(known.vault, harness.source.displayName);
      expect(
        await writer.update(typed(), handle: known.handle),
        isA<LoginIsSaved>(),
      );
      final saved = (await stored()).single;
      expect(text(saved, KdbxKeyCommon.PASSWORD), 'typed');
      expect(text(saved.history.last, KdbxKeyCommon.PASSWORD), 'old');
      expect(saved.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(harness.file.isDirty, isFalse);
    });

    test('says why it can not be changed', () async {
      SavedEntryProblem? problem() =>
          (writer.check(typed()) as LoginIsKnown).problem;
      expect(problem(), isNull);
      harness.source.readOnly = true;
      expect(problem(), SavedEntryProblem.readOnly);
      harness.source.readOnly = false;
      entry().setString(KdbxKeyCommon.TITLE, PlainValue('edited'));
      expect(problem(), SavedEntryProblem.unsavedEdits);
      // This is over before somebody has answered.
      final saving = harness.bloc.saveFile(harness.file);
      expect(problem(), isNull);
      await saving;
    });

    test('is never saved a second time', () async {
      expect(await save(), isA<LoginIsKnown>());
      expect(await save(typed(password: 'old')), isA<LoginIsSame>());
      expect(harness.source.written, isEmpty);
    });

    test('with two entries lets the user choose', () async {
      final group = harness.file.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(harness.file, group)
          ..setString(KdbxKeyCommon.TITLE, PlainValue('Second'))
          ..setString(KdbxKeyCommon.URL, PlainValue(site))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna')),
      );
      await harness.bloc.saveFile(harness.file);
      final known = (writer.check(typed()) as LoginIsKnown).entries;
      expect(known.map((e) => e.title), ['shop.example.net', 'Second']);
      await writer.update(typed(), handle: known.last.handle);
      expect(text(harness.entry('Second'), KdbxKeyCommon.PASSWORD), 'typed');
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
    });

    test('keeps everything if the update fails', () async {
      final handle = handleOf(writer.check(typed()));
      final before = harness.source.stored;
      final modified = entry().times.lastModificationTime.get();
      final revisions = entry().history.length;
      harness.source.failWrite = true;
      expect(
        await writer.update(typed(), handle: handle),
        failed(SavedEntryProblem.failed),
      );
      expect(harness.source.stored, before);
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
      expect(entry().times.lastModificationTime.get(), modified);
      expect(entry().history, hasLength(revisions));
      expect(harness.file.isDirty, isFalse);
      // The same question can be answered again.
      harness.source.failWrite = false;
      expect(
        await writer.update(typed(), handle: handle),
        isA<LoginIsSaved>(),
      );
    });

    for (final limit in [0, 2]) {
      test('keeps a full history of $limit if the update fails', () async {
        harness.file.body.meta.historyMaxItems.set(limit);
        for (final password in ['1', '2', '3', 'old']) {
          entry().setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString(password),
          );
          await harness.bloc.saveFile(harness.file);
        }
        List<String?> passwords() => [
          for (final version in entry().history) ...[
            text(version, KdbxKeyCommon.PASSWORD),
          ],
        ];
        expect(passwords(), ['2', '3'].take(limit));
        harness.source.failWrite = true;
        final answer = writer.check(typed());
        await writer.update(typed(), handle: handleOf(answer));
        expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
        expect(passwords(), ['2', '3'].take(limit));
        expect(harness.file.isDirty, isFalse);
      });
    }

    test('is updated once although the answer got lost', () async {
      final handle = handleOf(writer.check(typed()));
      harness.source.loseResponse = true;
      expect(
        await writer.update(typed(), handle: handle),
        failed(SavedEntryProblem.failed),
      );
      harness.source.loseResponse = false;
      expect(
        await writer.update(typed(), handle: handle),
        isA<LoginIsSame>(),
      );
      expect(harness.source.written, hasLength(1));
    });

    for (final duringWrite in [false, true]) {
      test('which changed elsewhere asks again '
          '(during the save: $duringWrite)', () async {
        final handle = handleOf(writer.check(typed()));
        Future<void> change() => elsewhere(
          (file) => file.body.rootGroup
              .getAllEntries()
              .singleWhere((e) => text(e, KdbxKeyCommon.URL) == site)
              .setString(
                KdbxKeyCommon.PASSWORD,
                ProtectedValue.fromString('elsewhere'),
              ),
        );
        if (duringWrite) {
          harness.source.beforeWrite = () async {
            harness.source.beforeWrite = null;
            await change();
          };
        } else {
          await change();
        }
        final now = harness.source.written.length;
        final answer = await writer.update(typed(), handle: handle);
        expect(answer, isA<LoginIsKnown>());
        expect(harness.source.written, hasLength(now));
        expect(text(entry(), KdbxKeyCommon.PASSWORD), 'elsewhere');
        expect(harness.file.isDirty, isFalse);
        expect(
          await writer.update(typed(), handle: handleOf(answer)),
          isA<LoginIsSaved>(),
        );
        expect(
          text((await stored()).single, KdbxKeyCommon.PASSWORD),
          'typed',
        );
        // One from before the change never works again.
        final third = typed(password: 'third');
        expect(
          await writer.update(third, handle: handle),
          isA<LoginIsKnown>(),
        );
        expect(
          text((await stored()).single, KdbxKeyCommon.PASSWORD),
          'typed',
        );
      });
    }

    test('is not merged after another save failed', () async {
      // Leaves only the save counter behind, which nobody is asked about.
      harness.source.failWrite = true;
      await expectLater(
        harness.bloc.saveFile(harness.file),
        throwsStateError,
      );
      harness.source.failWrite = false;
      expect(harness.file.isDirty, isTrue);
      expect(writer.problem, isNull);
      final handle = handleOf(writer.check(typed()));
      await elsewhere(
        (file) => file.body.rootGroup
            .getAllEntries()
            .singleWhere((e) => text(e, KdbxKeyCommon.URL) == site)
            .setString(
              KdbxKeyCommon.PASSWORD,
              ProtectedValue.fromString('elsewhere'),
            ),
      );
      final before = harness.source.stored;
      // The counter did not keep the new version from being loaded.
      final answer = await writer.update(typed(), handle: handle);
      expect(answer, isA<LoginIsKnown>());
      expect(harness.source.stored, before);
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'elsewhere');
      expect(
        await writer.update(typed(), handle: handleOf(answer)),
        isA<LoginIsSaved>(),
      );
    });

    test('does not ask forever if only the revision changed', () async {
      harness.source.revision++;
      expect(
        await writer.update(
          typed(),
          handle: handleOf(writer.check(typed())),
        ),
        isA<LoginIsSaved>(),
      );
      // A storage which always reports a conflict.
      harness.source.conflictOnWrite = true;
      final again = typed(password: 'third');
      expect(
        await writer.update(again, handle: handleOf(writer.check(again))),
        failed(SavedEntryProblem.failed),
      );
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'typed');
      expect(harness.file.isDirty, isFalse);
    });

    test('is not stored by a save which waited for a failed one', () async {
      final updating = Completer<void>();
      final fail = Completer<void>();
      harness.source.beforeWrite = () async {
        harness.source.beforeWrite = null;
        updating.complete();
        await fail.future;
        throw StateError('offline');
      };
      final update = writer.update(
        typed(),
        handle: handleOf(writer.check(typed())),
      );
      await updating.future;
      final waiting = harness.bloc.saveFile(harness.file);
      await pumpEventQueue();
      fail.complete();
      expect(await update, failed(SavedEntryProblem.failed));
      await waiting;
      expect(harness.source.written, hasLength(1));
      expect(text((await stored()).single, KdbxKeyCommon.PASSWORD), 'old');
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
      expect(harness.file.isDirty, isFalse);
    });

    test('is not merged into a version which was not loaded yet', () async {
      final release = harness.bloc.holdBackgroundRefresh(harness.file);
      await elsewhere(
        (file) => file.body.meta.databaseDescription.set('elsewhere'),
      );
      await expectLater(
        harness.bloc.reload(harness.opened).drain<void>(),
        throwsA(isA<StorageConflictException>()),
      );
      release();
      final before = harness.source.stored;
      expect(
        await harness.bloc.updateSavedPassword(
          entry(),
          'typed',
          loadLimit: const Duration(seconds: 10),
        ),
        SavedEntryProblem.changed,
      );
      expect(harness.source.stored, before);
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
      expect(
        harness.file.body.meta.databaseDescription.get(),
        'elsewhere',
      );
      expect(harness.file.isDirty, isFalse);
    });

    test('does not wait forever for the other version', () async {
      final gate = Completer<void>();
      harness.source.beforeWrite = () async {
        harness.source.beforeWrite = null;
        await elsewhere((file) => file.body.meta.databaseName.set('Other'));
        harness.source.loadGate = gate;
      };
      expect(
        await harness.bloc.updateSavedPassword(
          entry(),
          'typed',
          loadLimit: const Duration(milliseconds: 20),
        ),
        SavedEntryProblem.unreachable,
      );
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'old');
      expect(harness.file.isDirty, isFalse);
      gate.complete();
      await pumpEventQueue();
    });

    test('is updated although the vault was closed meanwhile', () async {
      final handle = handleOf(writer.check(typed()));
      harness.source.duringWrite = () =>
          harness.bloc.closeAllFiles(clearQuickUnlock: false);
      expect(
        await writer.update(typed(), handle: handle),
        isA<LoginIsSaved>(),
      );
      expect(text((await stored()).single, KdbxKeyCommon.PASSWORD), 'typed');
    });

    test('asks again after a change in the same second', () async {
      final handle = handleOf(writer.check(typed()));
      final modified = entry().times.lastModificationTime.get();
      await elsewhere((file) {
        final other = file.body.rootGroup.getAllEntries().singleWhere(
          (e) => text(e, KdbxKeyCommon.URL) == site,
        );
        other.setString(KdbxKeyCommon.TITLE, PlainValue('Elsewhere'));
        other.times.lastModificationTime.set(modified);
      });
      expect(await writer.update(typed(), handle: handle), isA<LoginIsKnown>());
      expect(harness.source.written, isEmpty);
    });

    test('which was deleted elsewhere is new', () async {
      final handle = handleOf(writer.check(typed()));
      await elsewhere(
        (file) => file.deletePermanently(
          file.body.rootGroup.getAllEntries().singleWhere(
            (e) => text(e, KdbxKeyCommon.URL) == site,
          ),
        ),
      );
      expect(await writer.update(typed(), handle: handle), isA<LoginIsNew>());
      expect(harness.source.written, isEmpty);
    });

    test('asks again after the handles are gone', () async {
      final handle = handleOf(writer.check(typed()));
      writer = LoginWriter(harness.bloc);
      expect(await writer.update(typed(), handle: handle), isA<LoginIsKnown>());
      expect(harness.source.written, isEmpty);
    });
  });

  group('undo', () {
    KdbxEntry entry() => harness.entry('shop.example.net');

    Future<void> update() async {
      await save(typed(password: 'old'));
      final handle = handleOf(writer.check(typed()));
      expect(
        await writer.update(typed(), handle: handle),
        isA<LoginIsSaved>(),
      );
      harness.source.written.clear();
    }

    Future<void> changeElsewhere(KdbxKey key, String value) => elsewhere(
      (file) => file.body.rootGroup
          .getAllEntries()
          .singleWhere((e) => text(e, KdbxKeyCommon.URL) == site)
          .setString(key, PlainValue(value)),
    );

    test('removes a new login', () async {
      await save();
      final uuid = entry().uuid;
      expect(await writer.undo(), isNull);
      expect(await stored(), isEmpty);
      // Other devices delete it too.
      expect(
        (await harness.readStored()).ctx.findDeletedObject(uuid),
        isNotNull,
      );
      expect(harness.file.hasChangesToSave, isFalse);
      // There is nothing left to do.
      harness.source.written.clear();
      expect(await writer.undo(), isNull);
      expect(harness.source.written, isEmpty);
      expect(writer.check(typed()), isA<LoginIsNew>());
    });

    test('keeps a new login if it fails', () async {
      await save();
      final before = harness.source.stored;
      harness.source.failWrite = true;
      expect(await writer.undo(), SavedEntryProblem.failed);
      expect(harness.source.stored, before);
      expect(writer.check(typed()), isA<LoginIsSame>());
      expect(writer.savedEntry, same(entry()));
      expect(harness.file.hasChangesToSave, isFalse);
      harness.source.failWrite = false;
      // The next save must not delete it, here or elsewhere.
      harness.file.body.rootGroup.getAllEntries().first.setString(
        KdbxKeyCommon.TITLE,
        PlainValue('edited'),
      );
      await harness.bloc.saveFile(harness.file);
      expect(await stored(), hasLength(1));
      expect(
        (await harness.readStored()).ctx.findDeletedObject(entry().uuid),
        isNull,
      );
      expect(await writer.undo(), isNull);
      expect(await stored(), isEmpty);
    });

    test('is not stored by a save which waited for a failed one', () async {
      await save();
      final saving = Completer<void>();
      final fail = Completer<void>();
      harness.source.beforeWrite = () async {
        harness.source.beforeWrite = null;
        saving.complete();
        await fail.future;
        throw StateError('offline');
      };
      final undoing = writer.undo();
      await saving.future;
      final waiting = harness.bloc.saveFile(harness.file);
      await pumpEventQueue();
      fail.complete();
      expect(await undoing, SavedEntryProblem.failed);
      await waiting;
      expect(await stored(), hasLength(1));
    });

    test('is done once although the answer got lost', () async {
      await save();
      harness.source.written.clear();
      harness.source.loseResponse = true;
      expect(await writer.undo(), SavedEntryProblem.failed);
      harness.source.loseResponse = false;
      expect(await writer.undo(), isNull);
      expect(harness.source.written, hasLength(1));
      expect(await stored(), isEmpty);
    });

    test('keeps what another device changed right before', () async {
      await save();
      harness.source.beforeWrite = () async {
        harness.source.beforeWrite = null;
        await elsewhere(
          (file) => file.body.rootGroup
              .getAllEntries()
              .firstWhere((e) => text(e, KdbxKeyCommon.URL) != site)
              .setString(KdbxKeyCommon.TITLE, PlainValue('elsewhere')),
        );
      };
      expect(await writer.undo(), isNull);
      expect(await stored(), isEmpty);
      final titles = (await harness.readStored()).body.rootGroup
          .getAllEntries()
          .map((e) => text(e, KdbxKeyCommon.TITLE));
      expect(titles, contains('elsewhere'));
    });

    test('gives up after the second conflict', () async {
      await save();
      harness.source.conflictOnWrite = true;
      expect(await writer.undo(), SavedEntryProblem.failed);
      expect(writer.check(typed()), isA<LoginIsSame>());
      expect(harness.file.hasChangesToSave, isFalse);
    });

    for (final key in [KdbxKeyCommon.PASSWORD, KdbxKey('Notes')]) {
      test('leaves a login with other ${key.key} alone', () async {
        await save();
        await changeElsewhere(key, 'elsewhere');
        final before = harness.source.stored;
        expect(await writer.undo(), SavedEntryProblem.changed);
        expect(harness.source.stored, before);
        expect(await stored(), hasLength(1));
      });
    }

    test('keeps a new login moved to another group elsewhere', () async {
      await save();
      await elsewhere((file) {
        final root = file.body.rootGroup;
        final login = root.getAllEntries().singleWhere(
          (e) => text(e, KdbxKeyCommon.URL) == site,
        );
        file.move(login, file.createGroup(parent: root, name: 'Filed'));
      });
      final before = harness.source.stored;
      expect(await writer.undo(), SavedEntryProblem.changed);
      expect(harness.source.stored, before);
      expect(await stored(), hasLength(1));
    });

    test('leaves a login alone that was changed and changed back', () async {
      await save();
      final last = await stored();
      await changeElsewhere(KdbxKeyCommon.TITLE, 'elsewhere');
      await changeElsewhere(
        KdbxKeyCommon.TITLE,
        text(last.single, KdbxKeyCommon.TITLE)!,
      );
      expect(await writer.undo(), SavedEntryProblem.changed);
    });

    test('has nothing to do if somebody deleted the login', () async {
      await save();
      harness.file.deleteEntry(entry());
      await harness.bloc.saveFile(harness.file);
      harness.source.written.clear();
      expect(await writer.undo(), isNull);
      expect(harness.source.written, isEmpty);
    });

    for (final limit in [null, 0]) {
      test('puts an old password back (history: $limit)', () async {
        if (limit != null) {
          harness.file.body.meta.historyMaxItems.set(limit);
          await harness.bloc.saveFile(harness.file);
        }
        await update();
        expect(await writer.undo(), isNull);
        final saved = (await stored()).single;
        expect(text(saved, KdbxKeyCommon.PASSWORD), 'old');
        expect(saved.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
        // In case the website took the new one after all.
        expect(
          saved.history.map((e) => text(e, KdbxKeyCommon.PASSWORD)),
          limit == 0 ? isEmpty : ['old', 'typed'],
        );
        expect(await writer.undo(), isNull);
        expect(harness.source.written, hasLength(1));
      });
    }

    test('removes a password where there was none', () async {
      await save(typed(password: 'old'));
      entry().setString(KdbxKeyCommon.PASSWORD, null);
      await harness.bloc.saveFile(harness.file);
      await writer.update(typed(), handle: handleOf(writer.check(typed())));
      expect(await writer.undo(), isNull);
      expect((await stored()).single.getString(KdbxKeyCommon.PASSWORD), isNull);
    });

    test('keeps the new password if it fails', () async {
      await update();
      final before = harness.source.stored;
      harness.source.failWrite = true;
      expect(await writer.undo(), SavedEntryProblem.failed);
      expect(harness.source.stored, before);
      expect(text(entry(), KdbxKeyCommon.PASSWORD), 'typed');
      expect(harness.file.hasChangesToSave, isFalse);
    });

    test('leaves an updated login alone that changed again', () async {
      await update();
      await changeElsewhere(KdbxKeyCommon.PASSWORD, 'elsewhere');
      expect(await writer.undo(), SavedEntryProblem.changed);
      expect(
        text((await stored()).single, KdbxKeyCommon.PASSWORD),
        'elsewhere',
      );
    });

    test('needs a save and its vault', () async {
      expect(await writer.undo(), SavedEntryProblem.failed);
      await save();
      await harness.bloc.closeAllFiles(clearQuickUnlock: false);
      expect(await writer.undo(), SavedEntryProblem.failed);
      expect(writer.savedEntry, isNull);
      expect(await stored(), hasLength(1));
    });
  });

  test('finds a login which another device saved meanwhile', () async {
    await elsewhere((file) {
      final group = file.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(file, group)
          ..setString(KdbxKeyCommon.URL, PlainValue(site))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna')),
      );
    });
    expect(writer.check(typed()), isA<LoginIsNew>());
    expect(await save(), isA<LoginIsKnown>());
    expect(harness.source.written, isEmpty);
  });

  group('if the file changes right before the write', () {
    void changeOnce(void Function(KdbxFile file) change) {
      harness.source.beforeWrite = () async {
        harness.source.beforeWrite = null;
        await elsewhere(change);
      };
    }

    test('finds the same login there', () async {
      changeOnce((file) {
        final group = file.body.rootGroup;
        group.addEntry(
          KdbxEntry.create(file, group)
            ..setString(KdbxKeyCommon.URL, PlainValue(site))
            ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna'))
            ..setString(
              KdbxKeyCommon.PASSWORD,
              ProtectedValue.fromString('typed'),
            ),
        );
      });
      expect(await save(), isA<LoginIsSame>());
      expect(harness.source.written, isEmpty);
      expect(await stored(), hasLength(1));
      expect(harness.file.isDirty, isFalse);
    });

    test('keeps the other change and saves once', () async {
      changeOnce((file) => file.body.meta.databaseDescription.set('elsewhere'));
      expect(await save(), isA<LoginIsSaved>());
      expect(harness.source.written, hasLength(1));
      expect(await stored(), hasLength(1));
      final file = await harness.readStored();
      expect(file.body.meta.databaseDescription.get(), 'elsewhere');
    });

    test('gives up after the second time', () async {
      harness.source.conflictOnWrite = true;
      expect(await save(), failed(SavedEntryProblem.failed));
      expect(writer.check(typed()), isA<LoginIsNew>());
      expect(harness.file.isDirty, isFalse);
      harness.source.conflictOnWrite = false;
      expect(await save(), isA<LoginIsSaved>());
      expect(await stored(), hasLength(1));
    });
  });

  test('keeps a setting which was changed during the download', () async {
    harness.source.revision++;
    final gate = harness.source.loadGate = Completer<void>();
    final preparing = harness.bloc.prepareSavedEntry(harness.file);
    await pumpEventQueue();
    await harness.bloc.updateOpenedFile(harness.opened, (b) => b.colorCode = 7);
    gate.complete();
    expect(await preparing, isNull);
    expect(harness.opened.openedFile.colorCode, 7);
  });

  test('is saved once although the answer got lost', () async {
    harness.source.loseResponse = true;
    expect(await save(), failed(SavedEntryProblem.failed));
    harness.source.loseResponse = false;
    expect(await save(), isA<LoginIsSame>());
    expect(await stored(), hasLength(1));
  });

  test('is saved once although an earlier save failed too', () async {
    harness.source.failWrite = true;
    await expectLater(harness.bloc.saveFile(harness.file), throwsStateError);
    harness.source
      ..failWrite = false
      ..loseResponse = true;
    expect(harness.file.isDirty, isTrue);
    expect(await save(), failed(SavedEntryProblem.failed));
    harness.source.loseResponse = false;
    expect(await save(), isA<LoginIsSame>());
    expect(await stored(), hasLength(1));
    expect(harness.file.isDirty, isFalse);
  });

  test('is not stored by a save which waited for a failed one', () async {
    final saving = Completer<void>();
    final fail = Completer<void>();
    harness.source.beforeWrite = () async {
      harness.source.beforeWrite = null;
      saving.complete();
      await fail.future;
      throw StateError('offline');
    };
    final first = save();
    await saving.future;
    final waiting = harness.bloc.saveFile(harness.file);
    await pumpEventQueue();
    fail.complete();
    expect(await first, failed(SavedEntryProblem.failed));
    await waiting;
    expect(harness.source.written, hasLength(1));
    expect(await stored(), isEmpty);
    expect(harness.file.isDirty, isFalse);
  });

  test('is saved although the vault was closed meanwhile', () async {
    harness.source.duringWrite = () =>
        harness.bloc.closeAllFiles(clearQuickUnlock: false);
    expect(await save(), isA<LoginIsSaved>());
    expect(await stored(), hasLength(1));
  });

  test('says why a vault takes no login', () async {
    Future<void> expectProblem(SavedEntryProblem problem) async {
      expect(await save(), failed(problem));
      expect(harness.source.written, isEmpty);
      expect(harness.file.body.rootGroup.getAllEntries(), hasLength(2));
    }

    harness.source.offline = true;
    await expectProblem(SavedEntryProblem.unreachable);
    harness.source.offline = false;

    harness.source.readOnly = true;
    expect(writer.vaults(), isEmpty);
    // It never takes a login, so there is nothing to ask.
    expect(writer.hasOthers, isFalse);
    expect(writer.problem, SavedEntryProblem.readOnly);
    await expectProblem(SavedEntryProblem.readOnly);
    harness.source.readOnly = false;

    final release = harness.bloc.holdBackgroundRefresh(harness.file);
    expect(writer.problem, SavedEntryProblem.unsavedEdits);
    expect(writer.hasOthers, isTrue);
    await expectProblem(SavedEntryProblem.unsavedEdits);
    release();

    harness.entry().setString(KdbxKeyCommon.URL, PlainValue('typing'));
    await expectProblem(SavedEntryProblem.unsavedEdits);
    await harness.bloc.saveFile(harness.file);
    harness.source.written.clear();
    expect(writer.problem, isNull);

    final hold = Completer<void>();
    harness.source.duringWrite = () => hold.future;
    final first = save();
    await pumpEventQueue();
    expect(writer.problem, SavedEntryProblem.busy);
    expect(writer.hasOthers, isTrue);
    // This save can still fail, and then the login goes away again.
    expect(writer.check(typed()), failed(SavedEntryProblem.busy));
    expect(
      await save(typed(username: 'ben')),
      failed(SavedEntryProblem.busy),
    );
    hold.complete();
    expect(await first, isA<LoginIsSaved>());
    expect(writer.check(typed()), isA<LoginIsSame>());
    expect(writer.hasOthers, isFalse);

    await harness.bloc.closeAllFiles(clearQuickUnlock: false);
    expect(writer.vaults(), isEmpty);
    expect(writer.problem, isNull);
  });

  group('a vault which was only just unlocked', () {
    /// Adds the login on another device.
    Future<void> addElsewhere(String password) => elsewhere((file) {
      final group = file.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(file, group)
          ..setString(KdbxKeyCommon.URL, PlainValue(site))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna'))
          ..setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString(password),
          ),
      );
    });

    test('is looked through in its current version', () async {
      await addElsewhere('typed');
      expect(writer.check(typed()), isA<LoginIsNew>());
      await writer.load();
      expect(writer.check(typed()), isA<LoginIsSame>());
      expect(harness.source.written, isEmpty);
    });

    test('never decides from an old copy', () async {
      await save();
      await save(typed(username: 'ben', password: 'old'));
      harness.source.offline = true;
      await writer.load();
      for (final login in [typed(), typed(username: 'ben')]) {
        expect(writer.check(login), failed(SavedEntryProblem.unreachable));
      }
      // What isn't there gets its answer when it is saved.
      final other = typed(username: 'carl');
      expect(writer.check(other), isA<LoginIsNew>());
      expect(await save(other), failed(SavedEntryProblem.unreachable));
      harness.source.offline = false;
      await writer.load();
      expect(writer.check(typed()), isA<LoginIsSame>());
      expect(writer.check(typed(username: 'ben')), isA<LoginIsKnown>());
    });

    test('never decides from a copy with unsaved changes', () async {
      await save(typed(password: 'old'));
      harness
          .entry('shop.example.net')
          .setString(KdbxKeyCommon.TITLE, PlainValue('edited'));
      await writer.load();
      expect(writer.check(typed()), failed(SavedEntryProblem.unsavedEdits));
    });

    test('counts although it is read-only', () async {
      await save();
      harness.source.readOnly = true;
      await writer.load();
      expect(writer.check(typed()), isA<LoginIsSame>());
    });

    test('counts more than the old copy of another one', () async {
      final other = UpgradeFileSource(
        await createKdbx3Fixture(),
        uuid: 'other-source',
      );
      await harness.bloc.openFile(other, kdbx3FixtureCredentials()).last;
      final otherFile = harness.bloc.fileForFileSource(other)!.kdbxFile;
      final group = otherFile.body.rootGroup;
      group.addEntry(
        KdbxEntry.create(otherFile, group)
          ..setString(KdbxKeyCommon.URL, PlainValue(site))
          ..setString(KdbxKeyCommon.USER_NAME, PlainValue('anna'))
          ..setString(
            KdbxKeyCommon.PASSWORD,
            ProtectedValue.fromString('typed'),
          ),
      );
      await harness.bloc.saveFile(otherFile);
      await addElsewhere('old');
      other.offline = true;
      await writer.load();
      final answer = writer.check(typed()) as LoginIsKnown;
      expect(answer.entries, hasLength(1));
    });
  });

  test('what somebody only typed into a vault is not saved yet', () async {
    await save(typed(password: 'old'));
    final entry = harness.file.body.rootGroup.getAllEntries().singleWhere(
      (entry) => entry.getString(KdbxKeyCommon.PASSWORD)?.getText() == 'old',
    )..setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('typed'));
    expect(writer.check(typed()), failed(SavedEntryProblem.unsavedEdits));
    // Nobody can save it there, so there is nothing to wait for either.
    harness.source.readOnly = true;
    expect(writer.check(typed()), failed(SavedEntryProblem.readOnly));
    expect(writer.hasOthers, isFalse);
    harness.source.readOnly = false;
    await harness.bloc.saveFile(entry.file);
    expect(writer.check(typed()), isA<LoginIsSame>());
    harness.source.readOnly = true;
    expect(writer.check(typed()), isA<LoginIsSame>());
  });

  test('never uses an excluded vault', () async {
    await save(typed(password: 'old'));
    final opened = harness.opened;
    await harness.bloc.updateOpenedFile(
      opened,
      (b) => b.autofillEnabled = false,
    );
    expect(writer.vaults(), isEmpty);
    expect(writer.problem, SavedEntryProblem.excluded);
    // Not even to say that it is there.
    expect(writer.check(typed()), isA<LoginIsNew>());
    expect(await save(), failed(SavedEntryProblem.failed));
  });
}
