import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';

import '../../util/passkey_fixture.dart';
import '../../util/test_util.dart';
import '../../util/test_util.mocks.dart';

void main() {
  PrintAppender.setupLogging();
  final testUtil = TestUtil();
  group('entry view model', () {
    late KdbxEntry entry;
    late MockKdbxBloc kdbxBloc;

    setUp(() {
      final file = testUtil.createFile();
      final rootGroup = file.body.rootGroup;
      entry = KdbxEntry.create(file, rootGroup);
      rootGroup.addEntry(entry);

      kdbxBloc = MockKdbxBloc();
      final fakeFile = OpenedFile(
        (b) => b
          ..lastOpenedAt = clock.now().toUtc()
          ..uuid = AppDataBloc.createUuid()
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = 'foo'
          ..name = 'bar',
      );
      final fakeKdbxOpenedFile = KdbxOpenedFile(
        fileSource: FileSourceUrl(
          Uri.parse('https://authpass.app/'),
          uuid: AppDataBloc.createUuid(),
        ),
        openedFile: fakeFile,
        kdbxFile: file,
        kdbxFileContent: FileContent(Uint8List(0)),
      );
      when(kdbxBloc.fileForKdbxFile(any)).thenReturn(fakeKdbxOpenedFile);
    });

    for (final (value, shown) in [
      (ProtectedValue.fromString(''), AppLocalizationsEn().noUsername),
      (PlainValue(''), AppLocalizationsEn().noUsername),
      (ProtectedValue.fromString('hidden'), '**********'),
      (PlainValue('someone'), 'someone'),
    ]) {
      testWidgets('the list shows $shown for a ${value.runtimeType}', (
        tester,
      ) async {
        entry.setString(KdbxKeyCommon.USER_NAME, value);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<Env>.value(value: await TestUtil.createEnv()),
              Provider.value(
                value: AppData((b) => b..fetchWebsiteIcons = false),
              ),
              Provider.value(value: CommonFields(AppLocalizationsEn())),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: PasswordEntryTile(
                  vm: EntryViewModel(entry, kdbxBloc),
                  isSelected: false,
                  search: null,
                ),
              ),
            ),
          ),
        );
        expect(find.text(shown), findsOneWidget);
      });
    }

    String? website(String value) {
      entry.setString(EntryViewModel.websiteKey, PlainValue(value));
      final vm = EntryViewModel(entry, kdbxBloc);
      return vm.website;
    }

    test('a password renamed to URL stays out of website icon requests', () {
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('private.example'),
      );
      entry.renameKey(KdbxKeyCommon.PASSWORD, EntryViewModel.websiteKey);
      expect(EntryViewModel(entry, kdbxBloc).website, isNull);
    });

    testWidgets('a password renamed to UserName stays masked on the list', (
      tester,
    ) async {
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('private'),
      );
      entry.renameKey(KdbxKeyCommon.PASSWORD, KdbxKeyCommon.USER_NAME);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MultiProvider(
              providers: [
                Provider.value(value: CommonFields(AppLocalizationsEn())),
                Provider<Env>.value(value: await TestUtil.createEnv()),
                Provider.value(
                  value: AppData((b) => b.fetchWebsiteIcons = false),
                ),
              ],
              child: PasswordEntryTile(
                vm: EntryViewModel(entry, kdbxBloc),
                isSelected: false,
                search: null,
              ),
            ),
          ),
        ),
      );
      expect(find.text('private'), findsNothing);
      expect(find.text('*' * 10), findsOneWidget);
    });

    test('an entry without passkey fields has no passkey', () {
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('a'));
      expect(EntryViewModel(entry, kdbxBloc).passkey, isNull);
    });

    test('a passkey is reduced to its site and account name', () {
      KdbxPasskey.write(entry, generatePasskey());
      final passkey = EntryViewModel(entry, kdbxBloc).passkey!;
      expect(passkey.site, 'example.com');
      expect(passkey.username, 'jane');
    });

    test('an incomplete or damaged passkey has no site', () {
      KdbxPasskey.write(entry, generatePasskey());
      for (final value in [
        null,
        PlainValue('damaged'),
        ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
      ]) {
        entry.removeString(KdbxPasskey.privateKey);
        entry.setString(KdbxPasskey.privateKey, value);
        final passkey = EntryViewModel(entry, kdbxBloc).passkey!;
        expect(passkey.site, isNull);
        expect(passkey.username, isEmpty);
      }
    });

    test('url transforms', () {
      // bloc.fileForFileSource()

      expect(website('authpass.app'), 'http://authpass.app/');
      // TODO we should probably fix this somehow.
      expect(website('authpass.app\nloremipsum'), 'http://authpass.app/');
      expect(website('\n\nauthpass.app\r\n'), 'http://authpass.app/');
      expect(website('\n\nauthpass.app//blubb\r\n'), 'http://authpass.app/');
      expect(website('   \n'), isNull);
    });

    for (final (url, expected) in [
      (
        'HTTPS://Example.COM/account?code=private#token',
        'https://example.com/',
      ),
      (
        'example.com:8080/a?next=https://other.example',
        'http://example.com:8080/',
      ),
      ('https://alex:secret@example.com/a?b=c#d', 'https://example.com/'),
      ('https://alex@example.com/a', 'https://example.com/'),
      ('alex:secret@example.com/a', 'http://example.com/'),
      ('alex@example.com', 'http://example.com/'),
      ('https://example.com:8443/a', 'https://example.com:8443/'),
      ('https://alex:secret@example.com:8443/a', 'https://example.com:8443/'),
      (
        'https://alex:secret@[2001:db8::1]:8443/a',
        'https://[2001:db8::1]:8443/',
      ),
      ('https://alex:secret@example.com/a\nmore', 'https://example.com/'),
      (
        'alex:secret@example.com\r\nbo:hidden@example.org',
        'http://example.com/',
      ),
    ]) {
      test('only scheme, host and port are left of ${Uri.encodeFull(url)}', () {
        expect(website(url), expected);
      });
    }

    test('only web addresses can be used to request an icon', () {
      for (final value in [
        'private-note',
        'a private note.example',
        'https://private%20note.example/path',
        'https:///private',
        'https://example.com:65536/',
        'file:///home/example.txt',
        'otpauth://totp/example?secret=private',
        'androidapp://app.example',
        'custom.example://account',
        'https://example..com/',
      ]) {
        expect(website(value), isNull, reason: value);
      }
    });

    // Not valid like this, but people do paste it.
    for (final url in [
      'https://alex:se@cret@example.com/a',
      'https://alex:se/cret@example.com/a',
      'https://alex:se#cret@example.com/a',
      'https://alex:se?cret@example.com/a',
      r'https://alex:se\cret@example.com/a',
      'https://alex:se cret@example.com/a',
      'ftp://alex:secret@example.com/a',
      'HTTPS://alex:secret@example.com/a',
    ]) {
      test('no part of the password is left of $url', () {
        expect(website(url) ?? '', isNot(contains('cret')));
      });
    }

    test('a protected address is never used', () {
      entry.setString(
        EntryViewModel.websiteKey,
        ProtectedValue.fromString('https://alex:secret@example.com/'),
      );
      expect(EntryViewModel(entry, kdbxBloc).website, isNull);
    });
  });
}
