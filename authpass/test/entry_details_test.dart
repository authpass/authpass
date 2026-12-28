import 'dart:convert';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/entry_field_draft.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/ui/screens/entry_form.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/entry_totp.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/mail/first_address_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show Mailbox;
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging_appenders/logging_appenders.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meta/meta.dart';
import 'package:openapi_base/openapi_base.dart' show ApiUuid;
import 'package:otpauth_migration/generated/GoogleAuthenticatorImport.pb.dart';
import 'package:otpauth_migration/otpauth_migration.dart';
import 'package:provider/provider.dart';

import 'util/passkey_fixture.dart';

class _FakeFeatureFlags extends Fake implements FeatureFlags {
  @override
  bool? get authpassCloud => true;
}

class _FakeCloudBloc extends Fake implements AuthPassCloudBloc {
  /// Whether the account has an address already.
  static bool hasAddress = true;

  final _addresses = LazyBehaviorSubject<MailboxList>(
    () async => MailboxList(
      mailboxes: [
        if (hasAddress) ...[
          Mailbox(
            id: ApiUuid.secure(),
            address: 'other@example.com',
            label: 'Other',
            entryUuid: '',
            createdAt: DateTime.utc(2026),
            isDisabled: false,
          ),
        ],
      ],
    ),
  );

  @override
  ReloadableValueStream<MailboxList> get mailboxList =>
      _addresses.streamReloadable();

  @override
  FeatureFlags get featureFlags => _FakeFeatureFlags();

  @override
  TokenStatus get tokenStatus => TokenStatus.confirmed;

  @override
  Future<String?> createMailbox({
    String label = CharConstants.empty,
    String entryUuid = CharConstants.empty,
  }) async => 'mailbox@example.com';
}

class _FakeAnalyticsEvents extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAnalytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _FakeAnalyticsEvents();
}

class _FakeEnv extends Fake implements Env {
  @override
  bool get isDebug => false;

  @override
  bool get featureFetchWebsiteIconEnabledByDefault => false;
}

class _FakeAppData extends Fake implements AppData {
  @override
  bool? get fetchWebsiteIcons => false;
}

class _FakeOpenedFile extends Fake implements OpenedFile {
  @override
  Color? get color => null;
}

class _FakeSource extends Fake implements FileSource {
  _FakeSource(this.supportsWrite);

  @override
  final bool supportsWrite;
}

class _FakeKdbxOpenedFile extends Fake implements KdbxOpenedFile {
  _FakeKdbxOpenedFile(bool writable) : fileSource = _FakeSource(writable);

  @override
  final FileSource fileSource;

  @override
  final OpenedFile openedFile = _FakeOpenedFile();
}

class _FakeKdbxBloc extends Fake implements KdbxBloc {
  bool writable = true;
  int saves = 0;
  StorageException? saveError;
  Object? revision;
  bool holding = false;

  @override
  Object? backgroundRevision(KdbxFile file) => revision;

  @override
  VoidCallback holdBackgroundRefresh(KdbxFile file) {
    holding = true;
    return () => holding = false;
  }

  @override
  KdbxOpenedFile fileForKdbxFile(KdbxFile file) =>
      _FakeKdbxOpenedFile(writable);

  @override
  final List<KdbxFile> openedFilesKdbx = [];

  @override
  bool isNewEntry(KdbxEntry entry) => false;

  @override
  bool discardUntouchedNewEntry(KdbxEntry entry) => false;

  @override
  void forgetNewEntry(KdbxEntry entry) {}

  @override
  Future<FileContent> saveFile(
    KdbxFile file, {
    FileSource? toFileSource,
    Credentials? updateCredentials,
    VaultProtection? updateProtection,
  }) async {
    saves++;
    if (saveError case final error?) {
      throw error;
    }
    return FileContent(Uint8List(0));
  }
}

/// Hosts one field like the entry details do: the field gets a new state when
/// its key changes, and the pending edits belong to the host.
class _FieldHost extends StatefulWidget {
  const _FieldHost({
    required this.entry,
    required this.commonFields,
    required this.pendingEdits,
  });

  final EntryFieldDraft entry;
  final CommonFields commonFields;
  final Map<KdbxKey, String> pendingEdits;

  @override
  State<_FieldHost> createState() => _FieldHostState();
}

class _FieldHostState extends State<_FieldHost> {
  final Map<KdbxKey, GlobalKey> _stateKeys = {};

  KdbxKey get _fieldKey =>
      widget.entry.keys.firstWhere((k) => k != KdbxKeyCommon.TITLE);

  @override
  Widget build(BuildContext context) {
    final key = _fieldKey;
    return Column(
      children: [
        EntryField(
          key: _stateKeys.putIfAbsent(key, GlobalKey.new),
          fieldType: FieldType.string,
          entry: widget.entry,
          fieldKey: key,
          commonField: widget.commonFields[key],
          pendingEdits: widget.pendingEdits,
          onValuesMoved: (keys) => setState(() {
            keys.forEach(_stateKeys.remove);
          }),
        ),
        const TextField(key: ValueKey('other')),
      ],
    );
  }
}

void _createFields(KdbxEntry entry, Map<String, String> fields) {
  for (final e in fields.entries) {
    entry.setString(KdbxKey(e.key), ProtectedValue.fromString(e.value));
  }
}

const _counterToken =
    'otpauth://hotp/sample?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&counter=1';

/// A made-up QR code of Google Authenticator with one counter-based token.
String _counterExport() => Uri(
  scheme: OtpAuthMigration.uriScheme,
  host: OtpAuthMigration.uriHost,
  queryParameters: {
    'data': base64.encode(
      (GoogleAuthenticatorImport()
            ..otpParameters.add(
              GoogleAuthenticatorImport_OtpParameters()
                ..name = 'sample'
                ..secret = ascii.encode('12345678901234567890')
                ..type = GoogleAuthenticatorImport_OtpType.OTP_TYPE_HOTP,
            ))
          .writeToBuffer(),
    ),
  },
).toString();

@isTest
void _testTotp(
  String description, {
  required Map<String, String> fields,
  required String expectCode,
  String? totpFieldName,
}) {
  totpFieldName ??= fields.containsKey('TOTP Secret')
      ? 'TOTP Secret'
      : fields.keys.first;
  testWidgets(description, (WidgetTester tester) async {
    // Build our app and trigger a frame.
    final file = KdbxFormat().create(
      Credentials.composite(ProtectedValue.fromString('asdf'), null),
      'test',
    );
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    _createFields(entry, fields);
    await withClock(
      Clock(() => DateTime.utc(2020, 1, 1).subtract(const Duration(hours: 1))),
      () async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales:
                const [Locale('en')] + AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MultiProvider(
                providers: [
                  Provider.value(value: CommonFields(AppLocalizationsEn())),
                ],
                child: EntryField(
                  fieldType: FieldType.otp,
                  entry: EntryFieldDraft(entry),
                  fieldKey: KdbxKey(totpFieldName!),
                  onValuesMoved: (_) {},
                ),
              ),
            ),
          ),
        );
        final w = find.descendant(
          of: find.byType(EntryField),
          matching: find.descendant(
            of: find.byType(OtpFieldEntryEditor),
            matching: find.byType(Text),
          ),
        );
        expect(w, findsOneWidget);
        final otpCode = w.evaluate().single.widget as Text;
        expect(otpCode.data, expectCode);
      },
    );
  });
}

void main() {
  PrintAppender.setupLogging();
  group('TOTP Codes', () {
    _testTotp(
      'base32 code',
      fields: {
        'TOTP Seed': '3TBQAZ2XLJ54LTUMVVLJTPAST5TZANMF',
        'TOTP Settings': '30;6',
      },
      expectCode: '059989',
    );
    _testTotp(
      'base32 with spaces',
      fields: {
        'TOTP Seed': 'g33a l2j6 hqzv djri wtwp 4yhv iu74 4ue4',
        'TOTP Settings': '30;6',
      },
      expectCode: '872187',
    );
    _testTotp(
      'base32 with empty settings',
      fields: {
        'TOTP Seed': 'g33a l2j6 hqzv djri wtwp 4yhv iu74 4ue4',
        'TOTP Settings': '',
      },
      expectCode: '872187',
    );
    _testTotp(
      'otpauth url',
      fields: {
        'otp':
            'otpauth://totp/test?secret=27zzsdziauhmftpf33sc5ksvmcn3crljhrusmxmmjt2tkht4huny5ozk&algorithm=SHA256&digits=6&period=30',
      },
      expectCode: '412013',
    );
    _testTotp(
      'legacy OTPAuth field still generates codes',
      fields: {
        'OTPAuth':
            'otpauth://totp/test?secret=27zzsdziauhmftpf33sc5ksvmcn3crljhrusmxmmjt2tkht4huny5ozk&algorithm=SHA256&digits=6&period=30',
      },
      expectCode: '412013',
    );
    _testTotp(
      'entry with both otp and legacy OTPAuth: standard field is used',
      fields: {
        'OTPAuth':
            'otpauth://totp/legacy?secret=g33al2j6hqzvdjriwtwp4yhviu744ue4',
        'otp':
            'otpauth://totp/test?secret=27zzsdziauhmftpf33sc5ksvmcn3crljhrusmxmmjt2tkht4huny5ozk&algorithm=SHA256&digits=6&period=30',
      },
      totpFieldName: 'otp',
      expectCode: '412013',
    );
    _testTotp(
      'entry with both otp and legacy OTPAuth: legacy field still works',
      fields: {
        'OTPAuth':
            'otpauth://totp/test?secret=27zzsdziauhmftpf33sc5ksvmcn3crljhrusmxmmjt2tkht4huny5ozk&algorithm=SHA256&digits=6&period=30',
        'otp': 'otpauth://totp/other?secret=g33al2j6hqzvdjriwtwp4yhviu744ue4',
      },
      totpFieldName: 'OTPAuth',
      expectCode: '412013',
    );
  });

  group('TOTP field name', () {
    final commonFields = CommonFields(AppLocalizationsEn());

    test('standard field is otp, as used by KeePassXC', () {
      expect(commonFields.otp.key.key, 'otp');
      expect(commonFields.isCommon(commonFields.otp.key), isTrue);
      expect(commonFields.otp.protect, isTrue);
    });

    test('legacy and compatibility fields are still recognized as TOTP', () {
      expect(commonFields.isTotp(KdbxKey('otp')), isTrue);
      expect(commonFields.isTotp(KdbxKey('OTPAuth')), isTrue);
      expect(commonFields.isTotp(KdbxKey('TOTP Seed')), isTrue);
      expect(commonFields.isTotp(KdbxKey('Password')), isFalse);
    });

    test('standard field is listed before the legacy field', () {
      final keys = commonFields.fields.map((f) => f.key.key).toList();
      expect(keys.indexOf('otp'), lessThan(keys.indexOf('OTPAuth')));
    });

    test('toUri generates an otpauth url', () {
      final value = OtpAuth(
        secret: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
      ).toUri().toString();
      expect(value, startsWith('otpauth://totp'));
    });

    test('setTotp stores otp and replaces the legacy field', () {
      final file = KdbxFormat().create(
        Credentials.composite(ProtectedValue.fromString('asdf'), null),
        'test',
      );
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      _createFields(entry, {
        'OTPAuth': 'otpauth://totp/a?secret=OLDOLDOLDOLDOLDO',
      });
      const url = 'otpauth://totp/a?secret=NEWNEWNEWNEWNEWN';
      final draft = EntryFieldDraft(entry);
      commonFields.setTotp(draft, url);
      expect(entry.getString(KdbxKey('otp')), isNull);
      expect(entry.getString(KdbxKey('OTPAuth')), isNotNull);
      draft.commit();
      expect(entry.getString(KdbxKey('otp'))?.getText(), url);
      expect(entry.getString(KdbxKey('OTPAuth')), isNull);
    });

    testWidgets('the button for a field asks for a name', (
      tester,
    ) async {
      KdbxKey? added;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Provider.value(
              value: commonFields,
              child: AddFieldButton(onAddField: (key) => added = key),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(AddFieldButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Security question');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(added?.key, 'Security question');
    });
  });

  group('EntryFieldDraft conflicts', () {
    late KdbxEntry entry;
    late EntryFieldDraft draft;
    final password = KdbxKeyCommon.PASSWORD;
    final renamed = KdbxKey('Renamed');

    setUp(() {
      final file = KdbxFormat().create(
        Credentials.composite(ProtectedValue.fromString('asdf'), null),
        'test',
      );
      entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(password, ProtectedValue.fromString('original'));
      draft = EntryFieldDraft(entry);
    });

    test('a rotated rename source survives a failed save and retry', () {
      draft.renameKey(password, renamed);
      entry.setString(password, ProtectedValue.fromString('rotated'));
      expect(draft.commit(), isFalse);
      expect(draft.getString(renamed)?.getText(), 'original');
      expect(draft.commit(), isFalse);
      expect(entry.getString(password)?.getText(), 'rotated');
      expect(entry.getString(renamed), isNull);
    });

    test('a merge changing how an empty value is stored is no conflict', () {
      for (final (before, after) in [
        (ProtectedValue.fromString(''), PlainValue('')),
        (PlainValue(''), ProtectedValue.fromString('')),
      ]) {
        entry.setString(password, before);
        final draft = EntryFieldDraft(entry);
        draft.setString(password, ProtectedValue.fromString('new'));
        entry.setString(password, after);
        expect(draft.commit(), isTrue);
        expect(entry.getString(password)?.getText(), 'new');
      }
    });

    test('a value which was empty before still blocks a stale edit', () {
      entry.setString(password, ProtectedValue.fromString(''));
      final draft = EntryFieldDraft(entry);
      draft.setString(password, ProtectedValue.fromString('mine'));
      entry.setString(password, ProtectedValue.fromString('theirs'));
      expect(draft.commit(), isFalse);
      expect(entry.getString(password)?.getText(), 'theirs');
    });

    test('a newer protected token blocks a stale repair', () {
      final key = KdbxKey('otp');
      entry.setString(
        key,
        ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
      );
      final repair = EntryFieldDraft(entry);
      repair.setString(key, ProtectedValue.fromString('MZXW6'));
      final newer = ProtectedValue.fromString('MZXW6YTB');
      entry.removeString(key);
      entry.setString(key, newer);
      expect(repair.commit(), isFalse);
      expect(entry.getString(key), same(newer));
    });

    test('a case-only rename elsewhere blocks a stale edit', () {
      draft.setString(password, ProtectedValue.fromString('changed'));
      entry.renameKey(password, KdbxKey('PASSWORD'));
      expect(draft.commit(), isFalse);
      expect(entry.stringEntries.map((e) => e.key.key), contains('PASSWORD'));
      expect(entry.getString(password)?.getText(), 'original');
    });

    test('an equivalent reload and a second save both succeed', () {
      draft.renameKey(password, renamed);
      entry.setString(password, ProtectedValue.fromString('original'));
      expect(draft.commit(), isTrue);
      draft.setString(renamed, ProtectedValue.fromString('changed'));
      expect(draft.commit(), isTrue);
      expect(entry.getString(renamed)?.getText(), 'changed');
    });
  });

  group('EntryFieldDraft ordering', () {
    late KdbxEntry entry;
    late EntryFieldDraft draft;

    List<String> draftKeys() => draft.keys.map((k) => k.key).toList();
    List<String> entryKeys() =>
        entry.stringEntries.map((e) => e.key.key).toList();

    setUp(() {
      final file = KdbxFormat().create(
        Credentials.composite(ProtectedValue.fromString('asdf'), null),
        'test',
      );
      entry = KdbxEntry.create(file, file.body.rootGroup);
      _createFields(entry, {
        'Alpha': 'a',
        'Beta': 'b',
        'Gamma': 'g',
        'Delta': 'd',
      });
      draft = EntryFieldDraft(entry);
    });

    test('a staged value edit keeps the field in place', () {
      draft.setString(KdbxKey('Beta'), PlainValue('edited'));
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
    });

    test('committed value edits keep their order in draft and entry', () {
      // Edit out of display order: neither field may move.
      draft.setString(KdbxKey('Gamma'), PlainValue('edited-g'));
      draft.setString(KdbxKey('Alpha'), PlainValue('edited-a'));
      expect(draft.commit(), isTrue);
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
      expect(entryKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
      expect(draft.getString(KdbxKey('Gamma'))?.getText(), 'edited-g');
    });

    test('a new field appends and a deletion moves nothing else', () {
      draft.setString(KdbxKey('Epsilon'), PlainValue('e'));
      draft.removeString(KdbxKey('Beta'));
      expect(draftKeys(), ['Alpha', 'Gamma', 'Delta', 'Epsilon']);
      expect(draft.commit(), isTrue);
      expect(draftKeys(), ['Alpha', 'Gamma', 'Delta', 'Epsilon']);
      expect(entryKeys(), ['Alpha', 'Gamma', 'Delta', 'Epsilon']);
    });

    test('a manual move swaps fields and survives commit and reopen', () {
      expect(draft.moveKey(KdbxKey('Beta'), 1, canMove: (_) => true), isTrue);
      expect(draftKeys(), ['Alpha', 'Gamma', 'Beta', 'Delta']);
      // No value changed: the move alone must reach the entry.
      expect(draft.commit(), isTrue);
      expect(entryKeys(), ['Alpha', 'Gamma', 'Beta', 'Delta']);
      expect(EntryFieldDraft(entry).keys.map((k) => k.key).toList(), [
        'Alpha',
        'Gamma',
        'Beta',
        'Delta',
      ]);
    });

    test('a manual move skips fields which cannot move', () {
      bool fixed(KdbxKey key) => key.key == 'Gamma';
      expect(
        draft.moveKey(KdbxKey('Beta'), 1, canMove: (key) => !fixed(key)),
        isTrue,
      );
      // Gamma stays at its position; Beta and Delta swap around it.
      expect(draftKeys(), ['Alpha', 'Delta', 'Gamma', 'Beta']);
    });

    test('a manual move at the edge does nothing', () {
      expect(
        draft.moveKey(KdbxKey('Alpha'), -1, canMove: (_) => true),
        isFalse,
      );
      expect(draft.moveKey(KdbxKey('Delta'), 1, canMove: (_) => true), isFalse);
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
    });

    test('only a move which happened reports a change', () {
      var changes = 0;
      final draft = EntryFieldDraft(entry, onChanged: () => changes++);
      draft.moveKey(KdbxKey('Alpha'), -1, canMove: (_) => true);
      expect(changes, 0);
      draft.moveKey(KdbxKey('Alpha'), 1, canMove: (_) => true);
      expect(changes, 1);
    });

    test('a field added elsewhere and then moved there is followed', () {
      entry.setString(KdbxKey('Epsilon'), PlainValue('e'));
      draft.refresh(hasPendingEdit: (_) => false);
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta', 'Epsilon']);
      entry.reorderStrings([KdbxKey('Epsilon')]);
      draft.refresh(hasPendingEdit: (_) => false);
      expect(draftKeys(), ['Epsilon', 'Alpha', 'Beta', 'Gamma', 'Delta']);
    });

    test('a field takes the place of another one', () {
      bool canMove(KdbxKey key) => key.key != 'Beta';
      bool moveTo(String key, String target) =>
          draft.moveTo(KdbxKey(key), KdbxKey(target), canMove: canMove);
      expect(moveTo('Delta', 'Alpha'), isTrue);
      // Beta can't be moved and stays the second one.
      expect(draftKeys(), ['Delta', 'Beta', 'Alpha', 'Gamma']);
      expect(moveTo('Delta', 'Gamma'), isTrue);
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
      for (final (key, target) in [
        ('Alpha', 'Alpha'),
        ('Alpha', 'Beta'),
        ('Beta', 'Alpha'),
        ('Alpha', 'Missing'),
      ]) {
        expect(moveTo(key, target), isFalse);
      }
      expect(draftKeys(), entryKeys());
    });

    test('a move skips a field deleted in the draft', () {
      draft.removeString(KdbxKey('Beta'));
      expect(draft.moveKey(KdbxKey('Alpha'), 1, canMove: (_) => true), isTrue);
      expect(draftKeys(), ['Gamma', 'Alpha', 'Delta']);
    });

    test('renaming onto a deleted field name keeps a single slot', () {
      draft.removeString(KdbxKey('Beta'));
      draft.renameKey(KdbxKey('Gamma'), KdbxKey('Beta'));
      expect(draftKeys(), ['Alpha', 'Beta', 'Delta']);
      expect(draft.commit(), isTrue);
      expect(entryKeys(), ['Alpha', 'Beta', 'Delta']);
      expect(draft.getString(KdbxKey('Beta'))?.getText(), 'g');
    });

    test('an external reorder is adopted on refresh', () {
      entry.reorderStrings([
        KdbxKey('Delta'),
        KdbxKey('Gamma'),
        KdbxKey('Beta'),
        KdbxKey('Alpha'),
      ]);
      draft.refresh(hasPendingEdit: (_) => false);
      expect(draftKeys(), ['Delta', 'Gamma', 'Beta', 'Alpha']);
    });

    test('saving an unrelated edit keeps an external reorder', () {
      entry.reorderStrings([
        KdbxKey('Delta'),
        KdbxKey('Gamma'),
        KdbxKey('Beta'),
        KdbxKey('Alpha'),
      ]);
      draft.setString(KdbxKey('Beta'), PlainValue('edited'));
      expect(draft.commit(), isTrue);
      expect(entryKeys(), ['Delta', 'Gamma', 'Beta', 'Alpha']);
      expect(draft.getString(KdbxKey('Beta'))?.getText(), 'edited');
    });

    test('a local and an external reorder conflict', () {
      draft.moveKey(KdbxKey('Alpha'), 1, canMove: (_) => true);
      entry.reorderStrings([
        KdbxKey('Delta'),
        KdbxKey('Gamma'),
        KdbxKey('Beta'),
        KdbxKey('Alpha'),
      ]);
      draft.setString(KdbxKey('Beta'), PlainValue('edited'));
      expect(draft.commit(), isFalse);
      // The draft keeps its edit, the entry keeps the external order.
      expect(draft.getString(KdbxKey('Beta'))?.getText(), 'edited');
      expect(entryKeys(), ['Delta', 'Gamma', 'Beta', 'Alpha']);
      expect(entry.getString(KdbxKey('Beta'))?.getText(), 'b');
    });

    group('a change of the fields elsewhere', () {
      final typed = PlainValue('typed');
      Set<KdbxKey> refresh() => draft.refresh(hasPendingEdit: (_) => false);
      void renameElsewhere() =>
          entry.renameKey(KdbxKey('Beta'), KdbxKey('Zeta'));

      for (final refreshed in [true, false]) {
        final when = refreshed ? 'after a refresh' : 'without a refresh';

        test('keeps the place of a renamed field $when', () {
          renameElsewhere();
          if (refreshed) {
            refresh();
            expect(draftKeys(), ['Alpha', 'Zeta', 'Gamma', 'Delta']);
          }
          draft.setString(KdbxKey('Alpha'), typed);
          expect(draft.commit(), isTrue);
          expect(entryKeys(), ['Alpha', 'Zeta', 'Gamma', 'Delta']);
          expect(draftKeys(), entryKeys());
        });

        test('keeps a rename next to a move in this editor $when', () {
          renameElsewhere();
          draft.moveKey(KdbxKey('Delta'), -1, canMove: (_) => true);
          if (refreshed) {
            refresh();
          }
          expect(draft.commit(), isTrue);
          expect(entryKeys(), ['Alpha', 'Zeta', 'Delta', 'Gamma']);
          expect(draftKeys(), entryKeys());
        });

        test('ignores a new spelling next to a move $when', () {
          entry.renameKey(KdbxKey('Beta'), KdbxKey('BETA'));
          draft.moveKey(KdbxKey('Delta'), -1, canMove: (_) => true);
          if (refreshed) {
            refresh();
          }
          expect(draft.commit(), isTrue);
          expect(entryKeys(), ['Alpha', 'BETA', 'Delta', 'Gamma']);
        });

        test('leaves a new field where it was put $when', () {
          draft.setString(KdbxKey('New'), typed);
          draft.moveKey(KdbxKey('New'), -1, canMove: (_) => true);
          expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'New', 'Delta']);
          entry.reorderStrings(
            ['Beta', 'Alpha', 'Gamma', 'Delta'].map(KdbxKey.new),
          );
          if (refreshed) {
            refresh();
          }
          expect(draft.commit(), isTrue);
          expect(entryKeys(), ['Beta', 'Alpha', 'Gamma', 'New', 'Delta']);
        });
      }

      test('is not taken for a move in this editor', () {
        renameElsewhere();
        refresh();
        entry.reorderStrings(
          ['Zeta', 'Delta', 'Gamma', 'Alpha'].map(KdbxKey.new),
        );
        refresh();
        expect(draftKeys(), ['Zeta', 'Delta', 'Gamma', 'Alpha']);
        draft.setString(KdbxKey('Alpha'), typed);
        expect(draft.commit(), isTrue);
        expect(entryKeys(), ['Zeta', 'Delta', 'Gamma', 'Alpha']);
      });
    });

    test('a rename keeps the field in place after commit', () {
      draft.renameKey(KdbxKey('Beta'), KdbxKey('BetaRenamed'));
      expect(draftKeys(), ['Alpha', 'BetaRenamed', 'Gamma', 'Delta']);
      expect(draft.commit(), isTrue);
      expect(draftKeys(), ['Alpha', 'BetaRenamed', 'Gamma', 'Delta']);
      expect(entryKeys(), ['Alpha', 'BetaRenamed', 'Gamma', 'Delta']);
    });

    test('a case-only rename keeps the field in place after commit', () {
      draft.renameKey(KdbxKey('Beta'), KdbxKey('BETA'));
      expect(draftKeys(), ['Alpha', 'BETA', 'Gamma', 'Delta']);
      expect(draft.commit(), isTrue);
      expect(draftKeys(), ['Alpha', 'BETA', 'Gamma', 'Delta']);
      expect(entryKeys(), ['Alpha', 'BETA', 'Gamma', 'Delta']);
    });

    testWidgets('move actions in the field menu report their direction', (
      tester,
    ) async {
      final defaultValueCheck = Provider.debugCheckInvalidValueType;
      Provider.debugCheckInvalidValueType = null;
      try {
        int? direction;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales:
                const [Locale('en')] + AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MultiProvider(
                providers: [
                  Provider.value(value: CommonFields(AppLocalizationsEn())),
                  Provider<AuthPassCloudBloc>.value(value: _FakeCloudBloc()),
                  Provider<Analytics>.value(value: _FakeAnalytics()),
                ],
                child: EntryField(
                  fieldType: FieldType.string,
                  entry: draft,
                  fieldKey: KdbxKey('Beta'),
                  onValuesMoved: (_) {},
                  onMove: (value) => direction = value,
                  canMoveUp: true,
                  canMoveDown: true,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byIcon(AppIcons.more));
        await tester.pumpAndSettle();
        expect(find.text('Move Up'), findsOneWidget);
        await tester.tap(find.text('Move Down'));
        await tester.pumpAndSettle();
        expect(direction, 1);
      } finally {
        Provider.debugCheckInvalidValueType = defaultValueCheck;
      }
    });

    test('an external value refresh keeps the field in place', () {
      entry.setString(KdbxKey('Beta'), PlainValue('refreshed'));
      final refreshed = draft.refresh(hasPendingEdit: (_) => false);
      expect(refreshed, contains(KdbxKey('Beta')));
      expect(draftKeys(), ['Alpha', 'Beta', 'Gamma', 'Delta']);
      expect(draft.getString(KdbxKey('Beta'))?.getText(), 'refreshed');
    });
  });

  group('Protected field editing', () {
    final formKey = GlobalKey<FormState>();
    late EntryFieldDraft draft;

    void save() {
      formKey.currentState!.save();
      draft.commit();
    }

    // the fake cloud bloc is a Listenable, which Provider would reject.
    final defaultValueCheck = Provider.debugCheckInvalidValueType;
    setUp(() => Provider.debugCheckInvalidValueType = null);
    tearDown(() => Provider.debugCheckInvalidValueType = defaultValueCheck);

    Future<KdbxEntry> pumpPasswordField(WidgetTester tester) async {
      final file = KdbxFormat().create(
        Credentials.composite(ProtectedValue.fromString('asdf'), null),
        'test',
      );
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('original'),
      );
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('title'));
      file.body.rootGroup.addEntry(entry);
      draft = EntryFieldDraft(entry);
      final commonFields = CommonFields(AppLocalizationsEn());
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MultiProvider(
              providers: [
                Provider.value(value: commonFields),
                Provider.value(value: KeyboardShortcutEvents()),
                Provider<AuthPassCloudBloc>.value(value: _FakeCloudBloc()),
                Provider<Analytics>.value(value: _FakeAnalytics()),
              ],
              child: Form(
                key: formKey,
                child: _FieldHost(
                  entry: draft,
                  commonFields: commonFields,
                  pendingEdits: {},
                ),
              ),
            ),
          ),
        ),
      );
      // reveal the protected field and start editing.
      await tester.tap(find.byType(ObscuredEntryFieldEditor));
      await tester.pump();
      await tester.pump();
      return entry;
    }

    testWidgets('edited password is not written before saving', (tester) async {
      final entry = await pumpPasswordField(tester);
      await tester.enterText(find.byType(TextFormField), 'clobbered');
      // moving the focus to another field hides the password again.
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
      // discarding the form: the entry must still have the saved password.
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
    });

    testWidgets('edited password is written when saving', (tester) async {
      final entry = await pumpPasswordField(tester);
      await tester.enterText(find.byType(TextFormField), 'changed');
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
      save();
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'changed');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    testWidgets('unprotecting a field does not write a pending edit', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      await tester.enterText(find.byType(TextFormField), 'clobbered');
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
      await tester.tap(find.byIcon(AppIcons.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppLocalizationsEn().fieldUnprotect));
      await tester.pumpAndSettle();
      // Neither the text nor its protection has changed in the entry.
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      save();
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'clobbered');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<PlainValue>());
    });

    testWidgets('a newer edit after unprotecting is not replaced', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      await tester.enterText(find.byType(TextFormField), 'P');
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      await tester.tap(find.byIcon(AppIcons.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppLocalizationsEn().fieldUnprotect));
      await tester.pumpAndSettle();
      // reveal again and replace the text with a newer edit.
      await tester.tap(find.byType(ObscuredEntryFieldEditor));
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'Q');
      await tester.tap(find.byIcon(AppIcons.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppLocalizationsEn().fieldProtect));
      await tester.pumpAndSettle();
      save();
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'Q');
    });

    Future<void> menu(WidgetTester tester, String label) async {
      await tester.tap(find.byIcon(AppIcons.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> editAndHide(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextFormField), text);
      await tester.tap(find.byKey(const ValueKey('other')));
      await tester.pump();
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
    }

    Future<void> rename(WidgetTester tester, String name) async {
      await menu(tester, AppLocalizationsEn().fieldRename);
      await tester.enterText(
        find.descendant(
          of: find.byType(SimplePromptDialog),
          matching: find.byType(TextField),
        ),
        name,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('renaming a field does not write its pending edit', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      await editAndHide(tester, 'changed');
      await rename(tester, 'Renamed');
      expect(entry.getString(KdbxKey('Renamed')), isNull);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    testWidgets('a renamed field saves its pending edit under the new key', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      await editAndHide(tester, 'changed');
      await rename(tester, 'Renamed');
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
      save();
      expect(entry.getString(KdbxKey('Renamed'))!.getText(), 'changed');
      expect(entry.getString(KdbxKey('Renamed')), isA<ProtectedValue>());
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isNull);
    });

    testWidgets('protecting a field does not write an unsaved edit', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      // make the field a plain one first, with its text field showing.
      await menu(tester, AppLocalizationsEn().fieldUnprotect);
      await tester.tap(find.byType(ObscuredEntryFieldEditor));
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'clobbered');
      await menu(tester, AppLocalizationsEn().fieldProtect);
      // discarding the form here leaves the stored text alone.
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      save();
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'clobbered');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    testWidgets('a generated email address does not bring back an old edit', (
      tester,
    ) async {
      final entry = await pumpPasswordField(tester);
      await editAndHide(tester, 'stale');
      await menu(tester, AppLocalizationsEn().fieldGenerateEmail);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'original');
      await menu(tester, AppLocalizationsEn().fieldProtect);
      save();
      expect(
        entry.getString(KdbxKeyCommon.PASSWORD)!.getText(),
        'mailbox@example.com',
      );
    });

    testWidgets('says what to know before the first email address', (
      tester,
    ) async {
      _FakeCloudBloc.hasAddress = false;
      addTearDown(() => _FakeCloudBloc.hasAddress = true);
      final loc = AppLocalizationsEn();
      final entry = await pumpPasswordField(tester);
      await editAndHide(tester, 'edited');
      await menu(tester, loc.fieldGenerateEmail);
      expect(find.byType(FirstAddressScreen), findsOneWidget);
      // Whoever goes back keeps what was there.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(FirstAddressScreen), findsNothing);
      save();
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'edited');

      await menu(tester, loc.fieldGenerateEmail);
      await tester.tap(find.text(loc.firstAddressCreate));
      await tester.pumpAndSettle();
      save();
      expect(
        entry.getString(KdbxKeyCommon.PASSWORD)!.getText(),
        'mailbox@example.com',
      );
    });
  });

  group('Protected field editing on the entry details', () {
    Future<void> save(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(AppIcons.save),
        ),
      );
      await tester.pumpAndSettle();
    }

    final passwordField = find.byWidgetPredicate(
      (w) => w is EntryField && w.fieldKey == KdbxKeyCommon.PASSWORD,
    );
    final renamedField = find.byWidgetPredicate(
      (w) => w is EntryField && w.fieldKey == KdbxKey('Renamed'),
    );

    final defaultValueCheck = Provider.debugCheckInvalidValueType;
    setUpAll(() => initializeDateFormatting('en'));
    setUp(() => Provider.debugCheckInvalidValueType = null);
    tearDown(() => Provider.debugCheckInvalidValueType = defaultValueCheck);

    Finder fieldNamed(String name) => find.byWidgetPredicate(
      (w) => w is EntryField && w.fieldKey == KdbxKey(name),
    );

    /// Leaves the form without saving.
    Future<void> close(WidgetTester tester) async {
      await tester.tap(find.byTooltip(AppLocalizationsEn().cancel));
      await tester.pumpAndSettle();
    }

    Future<void> edit(WidgetTester tester) async {
      await tester.tap(find.text(AppLocalizationsEn().editAction));
      await tester.pumpAndSettle();
    }

    Future<KdbxEntry> pumpEntry(
      WidgetTester tester, {
      Map<KdbxKey, StringValue> extra = const {},
      bool withPassword = true,
      bool withShortcuts = false,
      bool splitView = false,
      bool editing = true,
      _FakeKdbxBloc? bloc,
    }) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final file = KdbxFormat().create(
        Credentials.composite(ProtectedValue.fromString('asdf'), null),
        'test',
      );
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      if (withPassword) {
        entry.setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString('original'),
        );
      }
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('title'));
      for (final e in extra.entries) {
        entry.setString(e.key, e.value);
      }
      file.body.rootGroup.addEntry(entry);
      final kdbxBloc = bloc ?? _FakeKdbxBloc();
      final openEntry = OpenEntry();
      addTearDown(openEntry.dispose);
      // Exercise the real split-view selection callback without loading
      // the full vault list and its platform services.
      if (!splitView) {
        kdbxBloc.openedFilesKdbx.add(file);
      }
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales:
              const [Locale('en')] + AppLocalizations.supportedLocales,
          builder: (context, child) => MultiProvider(
            providers: [
              Provider.value(value: CommonFields(AppLocalizationsEn())),
              Provider.value(value: KeyboardShortcutEvents()),
              Provider.value(value: FormatUtils(locale: 'en')),
              Provider<KdbxBloc>.value(value: kdbxBloc),
              Provider.value(value: OpenedKdbxFiles({})),
              Provider<Env>.value(value: _FakeEnv()),
              Provider<AppData>.value(value: _FakeAppData()),
              Provider<AuthPassCloudBloc>.value(value: _FakeCloudBloc()),
              Provider<Analytics>.value(value: _FakeAnalytics()),
            ],
            child: withShortcuts
                ? KeyboardHandler(systemWideShortcuts: false, child: child!)
                : child,
          ),
          home: splitView
              ? ChangeNotifierProvider(
                  create: (_) => AppNavigation(),
                  child: MainAppTabletScaffold(
                    openEntry: openEntry,
                    listKey: GlobalKey(),
                    layout: MainLayout.rail,
                    hasNavigation: false,
                  ),
                )
              : Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      EntryDetailsScreen.route(entry: entry),
                    ),
                    child: const Text('open'),
                  ),
                ),
        ),
      );
      if (splitView) {
        tester
            .widget<PasswordList>(find.byType(PasswordList))
            .onEntrySelected(entry, EntrySelectionType.activeOpen);
      } else {
        await tester.tap(find.text('open'));
      }
      await tester.pumpAndSettle();
      if (editing) {
        await edit(tester);
      }
      return entry;
    }

    List<String> recordClipboard(WidgetTester tester) {
      final writes = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final data = call.arguments as Map<Object?, Object?>;
            writes.add(data['text'] as String);
          }
          return null;
        },
      );
      return writes;
    }

    testWidgets('TOTP shortcut copies the updated standard code', (
      tester,
    ) async {
      final writes = recordClipboard(tester);
      var now = DateTime.fromMillisecondsSinceEpoch(44999, isUtc: true);
      await withClock(Clock(() => now), () async {
        final entry = await pumpEntry(
          tester,
          withShortcuts: true,
          extra: {
            KdbxKey('OTPAuth'): ProtectedValue.fromString('MZXW6'),
            KdbxKey('otp'): ProtectedValue.fromString(
              'key=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&step=45&size=6',
            ),
          },
        );
        await tester.pump();
        final standard = find.descendant(
          of: fieldNamed('otp'),
          matching: find.byType(OtpFieldEntryEditor),
        );
        final before = tester.widget<OtpFieldEntryEditor>(standard);
        expect(before.otpCode, '755224');
        expect(before.period, 45);
        expect(before.elapsed, 44);
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        final after = tester.widget<OtpFieldEntryEditor>(standard);
        expect(after.otpCode, '287082');
        expect(after.elapsed, 0);
        Actions.invoke(tester.element(standard), CopyTotpIntent());
        await tester.pump();
        expect(writes, ['287082']);

        // Replace the token before the next timer tick.
        CommonFields(AppLocalizationsEn()).setTotp(
          tester.widget<EntryDetails>(find.byType(EntryDetails)).fields,
          'otpauth://totp/test?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'
          '&digits=8',
        );
        Actions.invoke(tester.element(standard), CopyTotpIntent());
        await tester.pump();
        expect(writes, ['287082', '94287082']);
        expect(entry.getString(KdbxKey('OTPAuth')), isNotNull);
        await save(tester);
        expect(entry.getString(KdbxKey('OTPAuth')), isNull);
      });
    });

    testWidgets('malformed TOTP displays a localized error without input', (
      tester,
    ) async {
      final writes = recordClipboard(tester);
      await pumpEntry(
        tester,
        withShortcuts: true,
        extra: {
          KdbxKey('OTPAuth'): ProtectedValue.fromString('MZXW6'),
          KdbxKey('otp'): ProtectedValue.fromString('key=MZXW6&step=PRIVATE'),
        },
      );
      await tester.pump();
      Actions.invoke(tester.element(fieldNamed('otp')), CopyTotpIntent());
      await tester.pump();
      expect(writes, isEmpty);
      final loc = AppLocalizationsEn();
      expect(
        find.text(loc.otpErrorMessageGeneration(loc.otpInvalidKeyBody)),
        findsOneWidget,
      );
      expect(find.textContaining('PRIVATE'), findsNothing);
      expect(find.text(loc.copiedFieldEmpty(loc.fieldTotp)), findsNothing);
    });

    testWidgets('a counter token shows no code, only that it is unsupported', (
      tester,
    ) async {
      final writes = recordClipboard(tester);
      final entry = await pumpEntry(
        tester,
        withShortcuts: true,
        extra: {
          KdbxKey('OTPAuth'): ProtectedValue.fromString('MZXW6'),
          KdbxKey('otp'): ProtectedValue.fromString(_counterToken),
        },
      );
      await tester.pump();
      final field = fieldNamed('otp');
      final loc = AppLocalizationsEn();
      expect(
        find.descendant(
          of: field,
          matching: find.text(loc.otpUnsupportedTokenBody),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: field, matching: find.byType(OtpFieldEntryEditor)),
        findsNothing,
      );
      Actions.invoke(tester.element(field), CopyTotpIntent());
      await tester.pump();
      expect(writes, isEmpty);
      expect(entry.getString(KdbxKey('otp'))?.getText(), _counterToken);
    });

    for (final (name, input) in [
      ('address', _counterToken),
      ('Google Authenticator export', _counterExport()),
    ]) {
      testWidgets('a counter token is not added from an $name', (tester) async {
        final entry = await pumpEntry(tester);
        final loc = AppLocalizationsEn();
        await tester.tap(find.text(loc.entryFormTypeCode));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(SimplePromptDialog),
            matching: find.byType(TextField),
          ),
          input,
        );
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text(loc.otpUnsupportedTokenTitle), findsOneWidget);
        expect(find.text(loc.otpUnsupportedTokenBody), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(fieldNamed('otp'), findsNothing);
        expect(entry.getString(KdbxKey('otp')), isNull);
      });
    }

    testWidgets('a code is not listed among the other fields', (tester) async {
      await pumpEntry(
        tester,
        extra: {
          KdbxKey('TOTP Seed'): PlainValue('3TBQAZ2XLJ54LTUMVVLJTPAST5TZANMF'),
        },
      );
      final loc = AppLocalizationsEn();
      expect(fieldNamed('TOTP Seed'), findsOneWidget);
      expect(find.text(loc.entryFormMoreFields), findsNothing);
      expect(find.text(loc.entryFormTypeCode), findsNothing);
    });

    testWidgets('unmounted preferred TOTP never copies a seed or legacy code', (
      tester,
    ) async {
      final writes = recordClipboard(tester);
      await pumpEntry(
        tester,
        withShortcuts: true,
        extra: {KdbxKey('OTPAuth'): ProtectedValue.fromString('MZXW6')},
      );
      await tester.pump();
      final draft = tester
          .widget<EntryDetails>(find.byType(EntryDetails))
          .fields;
      draft.setString(KdbxKey('otp'), ProtectedValue.fromString('MZXW6YTB'));
      // The draft has a preferred token before the field widget is mounted.
      expect(fieldNamed('otp'), findsNothing);
      Actions.invoke(tester.element(fieldNamed('OTPAuth')), CopyTotpIntent());
      await tester.pump();
      expect(writes, isEmpty);
    });

    testWidgets('Save can replace an unreadable protected TOTP', (
      tester,
    ) async {
      final key = KdbxKey('otp');
      final invalid = ProtectedValue.fromBinary(Uint8List.fromList([0xff]));
      final entry = await pumpEntry(tester, extra: {key: invalid});
      expect(find.byType(OtpFieldEntryEditor), findsNothing);
      final draft = tester
          .widget<EntryDetails>(find.byType(EntryDetails))
          .fields;
      const url = 'otpauth://totp/test?secret=MZXW6';
      CommonFields(AppLocalizationsEn()).setTotp(draft, url);
      await tester.pumpAndSettle();
      expect(entry.getString(key), same(invalid));
      await save(tester);
      expect(entry.getString(key), isA<ProtectedValue>());
      expect(entry.getString(key)?.getText(), url);
    });

    testWidgets('unreadable Tray settings leave a valid URI usable', (
      tester,
    ) async {
      final settings = KdbxKey('TOTP Settings');
      final invalid = ProtectedValue.fromBinary(Uint8List.fromList([0xff]));
      final entry = await pumpEntry(
        tester,
        extra: {
          KdbxKey('otp'): ProtectedValue.fromString(
            'otpauth://totp/test?secret=MZXW6',
          ),
          settings: invalid,
        },
      );
      expect(find.byType(OtpFieldEntryEditor), findsOneWidget);
      expect(
        find.text(AppLocalizationsEn().otpInvalidKeyTitle),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'title'),
        'updated title',
      );
      await tester.pump();
      await save(tester);
      expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'updated title');
      expect(entry.getString(settings), same(invalid));
    });

    Future<void> refresh(
      WidgetTester tester,
      _FakeKdbxBloc bloc,
      KdbxFile remote,
    ) async {
      final file = bloc.openedFilesKdbx.single;
      final plan = (await tester.runAsync(() async {
        return file.prepareRefresh(await remote.save());
      }))!;
      bloc.revision = Object();
      expect(plan.apply(), isNotNull);
      await tester.pumpAndSettle();
    }

    testWidgets('a refresh rebuilds the open entry and retires a deletion', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(tester, bloc: bloc);
      expect(find.widgetWithText(TextFormField, 'title'), findsOneWidget);
      final file = entry.file;
      final remote = (await tester.runAsync(() async {
        return file.kdbxFormat.read(await file.save(), file.credentials);
      }))!;
      final incoming = remote.body.rootGroup.entries.single;
      incoming.label = 'from origin';

      await refresh(tester, bloc, remote);
      expect(find.widgetWithText(TextFormField, 'from origin'), findsOneWidget);
      expect(bloc.holding, isFalse);
      remote.deletePermanently(incoming);
      await refresh(tester, bloc, remote);
      expect(find.byType(EntryDetails), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('uncommitted text holds the refresh until the editor closes', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(tester, bloc: bloc);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'title'),
        'pending',
      );
      await tester.pump();
      expect(entry.label, 'title');
      expect(bloc.holding, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(bloc.holding, isFalse);
    });

    Future<void> editPassword(WidgetTester tester) async {
      // reveal the protected field and edit it, then hide it again.
      await tester.tap(
        find.descendant(
          of: passwordField,
          matching: find.byType(ObscuredEntryFieldEditor),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: passwordField,
          matching: find.byType(TextFormField),
        ),
        'changed',
      );
      await tester.tap(find.widgetWithText(TextFormField, 'title'));
      await tester.pump();
      expect(
        find.descendant(
          of: passwordField,
          matching: find.byType(ObscuredEntryFieldEditor),
        ),
        findsOneWidget,
      );
    }

    Future<KdbxEntry> pumpDetails(WidgetTester tester) async {
      final entry = await pumpEntry(tester);
      await editPassword(tester);
      return entry;
    }

    Future<void> menu(WidgetTester tester, Finder field, String label) async {
      final loc = AppLocalizationsEn();
      // A field of the user shows these without a menu.
      final widget = tester.widget<EntryField>(field);
      final direct = widget.commonField == null
          ? {
              loc.fieldRename: widget.fieldKey.key,
              loc.fieldProtect: loc.entryFormHideValue,
              loc.fieldUnprotect: loc.entryFormHideValue,
              loc.deleteAction: loc.entryFormRemoveField,
            }[label]
          : null;
      if (direct != null) {
        await tester.tap(
          find.descendant(of: field, matching: find.text(direct)),
        );
        await tester.pumpAndSettle();
        return;
      }
      await tester.tap(
        find.descendant(of: field, matching: find.byIcon(AppIcons.more)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> rename(
      WidgetTester tester, {
      Finder? field,
      String name = 'Renamed',
    }) async {
      await menu(
        tester,
        field ?? passwordField,
        AppLocalizationsEn().fieldRename,
      );
      await tester.enterText(
        find.descendant(
          of: find.byType(SimplePromptDialog),
          matching: find.byType(TextField),
        ),
        name,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Future<void> delete(WidgetTester tester, Finder field) =>
        menu(tester, field, AppLocalizationsEn().deleteAction);

    /// Types into a field which shows its text field.
    Future<void> type(WidgetTester tester, Finder field, String text) async {
      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextFormField)),
        text,
      );
      await tester.pump();
    }

    String? textOf(KdbxEntry entry, String name) =>
        entry.getString(KdbxKey(name))?.getText();

    /// Every stored value, so that a test can tell an edit was not copied.
    List<String?> allTexts(KdbxEntry entry) =>
        entry.stringEntries.map((e) => e.value?.getText()).toList();

    void expectShowsNoText(Finder field, String text) => expect(
      find.descendant(of: field, matching: find.text(text)),
      findsNothing,
    );

    testWidgets('a first password stays masked and protected across renames', (
      tester,
    ) async {
      final entry = await pumpEntry(tester, withPassword: false);
      await type(tester, passwordField, 'fresh');
      await tester.tap(find.widgetWithText(TextFormField, 'title'));
      await tester.pump();
      await rename(tester);
      expectShowsNoText(renamedField, 'fresh');
      expect(find.byType(ObscuredEntryFieldEditor), findsOneWidget);
      expect(allTexts(entry), isNot(contains('fresh')));
      await rename(tester, field: renamedField, name: 'Secret');
      expectShowsNoText(fieldNamed('Secret'), 'fresh');
      await save(tester);
      expect(textOf(entry, 'Secret'), 'fresh');
      expect(entry.getString(KdbxKey('Secret')), isA<ProtectedValue>());
      expect(textOf(entry, 'Password') ?? '', isEmpty);
      final saved = await tester.runAsync(() async {
        final bytes = await entry.file.save();
        final file = await KdbxFormat().read(
          bytes,
          Credentials(ProtectedValue.fromString('asdf')),
        );
        return file.body.rootGroup.getAllEntries().single;
      });
      expect(saved!.getString(KdbxKey('Secret')), isA<ProtectedValue>());
      expect(textOf(saved, 'Secret'), 'fresh');
    });

    // Older versions stored empty passwords like this.
    testWidgets('a password for an unprotected empty field is protected', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        withPassword: false,
        extra: {KdbxKeyCommon.PASSWORD: PlainValue('')},
      );
      await type(tester, passwordField, 'fresh');
      await tester.tap(find.widgetWithText(TextFormField, 'title'));
      await tester.pump();
      expectShowsNoText(passwordField, 'fresh');
      await save(tester);
      expect(textOf(entry, 'Password'), 'fresh');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    testWidgets('an empty password can be left unprotected', (tester) async {
      final entry = await pumpEntry(
        tester,
        withPassword: false,
        extra: {KdbxKeyCommon.PASSWORD: PlainValue('')},
      );
      final loc = AppLocalizationsEn();
      await menu(tester, passwordField, loc.fieldUnprotect);
      await type(tester, passwordField, 'fresh');
      await save(tester);
      expect(textOf(entry, 'Password'), 'fresh');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<PlainValue>());
    });

    testWidgets('a plain field moved to an empty Password becomes protected', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        withPassword: false,
        extra: {KdbxKey('Secret'): PlainValue('original')},
      );
      await type(tester, fieldNamed('Secret'), 'edited');
      await rename(tester, field: fieldNamed('Secret'), name: 'Password');
      expectShowsNoText(passwordField, 'edited');
      expect(textOf(entry, 'Password'), isNull);
      expect(textOf(entry, 'Secret'), 'original');
      await save(tester);
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(textOf(entry, 'Password'), 'edited');
    });

    testWidgets('a first password blocks a rename even before it is saved', (
      tester,
    ) async {
      final entry = await pumpEntry(tester, withPassword: false);
      await type(tester, passwordField, 'fresh');
      await tester.tap(find.widgetWithText(TextFormField, 'title'));
      await tester.pump();
      await rename(tester, field: fieldNamed('Title'), name: 'password');
      expect(textOf(entry, 'Title'), 'title');
      expect(textOf(entry, 'Password'), isNull);
      await save(tester);
      expect(textOf(entry, 'Password'), 'fresh');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    testWidgets('a rename cannot overwrite an unsaved username', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Login'): PlainValue('bob')},
      );
      await type(tester, fieldNamed('Login'), 'bobby');
      await type(tester, fieldNamed('UserName'), 'keep me');
      await rename(tester, field: fieldNamed('Login'), name: 'username');
      expect(
        find.text(AppLocalizationsEn().entryFieldNameInUse),
        findsOneWidget,
      );
      await save(tester);
      expect(textOf(entry, 'UserName'), 'keep me');
      expect(textOf(entry, 'Login'), 'bobby');
    });

    testWidgets('a rename cannot replace a hidden pending password', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await rename(tester, field: fieldNamed('Title'), name: 'Password');
      expect(textOf(entry, 'Password'), 'original');
      expectShowsNoText(passwordField, 'changed');
      await save(tester);
      expect(textOf(entry, 'Password'), 'changed');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(textOf(entry, 'Title'), 'title');
    });

    testWidgets('a rename cannot overwrite a stored custom field', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Login'): PlainValue('bob')},
      );
      await rename(tester, name: 'LOGIN');
      expect(textOf(entry, 'Login'), 'bob');
      expect(textOf(entry, 'Password'), 'original');
    });

    testWidgets('case-only rename preserves spelling and the unsaved edit', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('custom'): PlainValue('value')},
      );
      await type(tester, fieldNamed('custom'), 'edited');
      await rename(tester, field: fieldNamed('custom'), name: 'Custom');
      await save(tester);
      expect(entry.stringEntries.map((e) => e.key.key), contains('Custom'));
      expect(textOf(entry, 'Custom'), 'edited');
    });

    testWidgets('a rename cannot turn an edited field into OTP data', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Seed'): PlainValue('old')},
      );
      await type(tester, fieldNamed('Seed'), 'edited');
      final fields = CommonFields(AppLocalizationsEn());
      for (final field in [
        fields.otp,
        fields.otpAuthLegacy,
        fields.otpAuthCompat1,
        fields.otpAuthCompat1Settings,
      ]) {
        await rename(
          tester,
          field: fieldNamed('Seed'),
          name: field.key.key.toUpperCase(),
        );
        expect(
          find.text(AppLocalizationsEn().entryFieldNameReserved),
          findsOneWidget,
        );
        expect(entry.getString(field.key), isNull);
        expect(textOf(entry, 'Seed'), 'old');
      }
      await save(tester);
      expect(textOf(entry, 'Seed'), 'edited');
    });

    // https://github.com/authpass/authpass/issues/460
    testWidgets('renaming an edited password leaves an empty Password', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await rename(tester);
      expectShowsNoText(passwordField, 'changed');
      expect(renamedField, findsOneWidget);
      await save(tester);
      expect(textOf(entry, 'Renamed'), 'changed');
      expect(entry.getString(KdbxKey('Renamed')), isA<ProtectedValue>());
      expect(textOf(entry, 'Password') ?? '', isEmpty);
    });

    // https://github.com/authpass/authpass/issues/460
    testWidgets('deleting an edited password does not bring it back', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await delete(tester, passwordField);
      expectShowsNoText(passwordField, 'changed');
      // the edit never reached the entry, so discarding leaves nothing.
      expect(allTexts(entry), isNot(contains('changed')));
      await save(tester);
      expect(textOf(entry, 'Password') ?? '', isEmpty);
      expect(allTexts(entry), isNot(contains('changed')));
    });

    testWidgets('renaming an edited password back to Password keeps the '
        'edit', (tester) async {
      final entry = await pumpDetails(tester);
      await rename(tester);
      await rename(tester, field: renamedField, name: 'Password');
      expect(renamedField, findsNothing);
      await save(tester);
      expect(textOf(entry, 'Password'), 'changed');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey('Renamed')), isNull);
    });

    testWidgets('the empty Password left by a rename takes a new edit', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await rename(tester);
      await type(tester, passwordField, 'fresh');
      await tester.tap(find.widgetWithText(TextFormField, 'title'));
      await tester.pump();
      await save(tester);
      expect(textOf(entry, 'Password'), 'fresh');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(textOf(entry, 'Renamed'), 'changed');
    });

    testWidgets('undo in the field left by a delete has no old text', (
      tester,
    ) async {
      // the text field records its undo history with a delay.
      const settle = Duration(seconds: 1);
      Future<void> undo() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump(settle);
      }

      final entry = await pumpEntry(
        tester,
        extra: {KdbxKeyCommon.USER_NAME: PlainValue('bob')},
      );
      final userName = fieldNamed('UserName');
      final userNameText = find.descendant(
        of: userName,
        matching: find.byType(TextField),
      );
      await tester.tap(userNameText);
      await tester.pump(settle);
      await type(tester, userName, 'bobby');
      await tester.pump(settle);
      await type(tester, userName, 'bobby2');
      await tester.pump(settle);
      // undo works in this field: it goes back to the earlier edit.
      await undo();
      expect(
        find.descendant(of: userName, matching: find.text('bobby')),
        findsOneWidget,
      );
      await delete(tester, userName);
      await tester.tap(userNameText);
      await tester.pump(settle);
      await undo();
      expectShowsNoText(userName, 'bobby');
      expectShowsNoText(userName, 'bob');
      await save(tester);
      expect(textOf(entry, 'UserName') ?? '', isEmpty);
    });

    testWidgets('renaming an edited plain default field moves the edit', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKeyCommon.USER_NAME: PlainValue('bob')},
      );
      final userName = fieldNamed('UserName');
      await type(tester, userName, 'bobby');
      await rename(tester, field: userName, name: 'Login');
      expectShowsNoText(userName, 'bobby');
      expectShowsNoText(userName, 'bob');
      expect(textOf(entry, 'Login'), isNull);
      expect(textOf(entry, 'UserName'), 'bob');
      await save(tester);
      expect(textOf(entry, 'Login'), 'bobby');
      expect(textOf(entry, 'UserName') ?? '', isEmpty);
    });

    testWidgets('deleting an edited plain default field does not bring it '
        'back', (tester) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKeyCommon.USER_NAME: PlainValue('bob')},
      );
      final userName = fieldNamed('UserName');
      await type(tester, userName, 'bobby');
      await delete(tester, userName);
      expectShowsNoText(userName, 'bobby');
      await save(tester);
      expect(textOf(entry, 'UserName') ?? '', isEmpty);
    });

    testWidgets('renaming an edited plain custom field moves the edit', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Foo'): PlainValue('a')},
      );
      await type(tester, fieldNamed('Foo'), 'ab');
      await rename(tester, field: fieldNamed('Foo'), name: 'Bar');
      expect(fieldNamed('Foo'), findsNothing);
      await save(tester);
      expect(textOf(entry, 'Bar'), 'ab');
      expect(entry.getString(KdbxKey('Foo')), isNull);
    });

    testWidgets('moving a field keeps its unsaved text and is saved', (
      tester,
    ) async {
      final loc = AppLocalizationsEn();
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(
        tester,
        bloc: bloc,
        extra: {
          KdbxKey('Foo'): PlainValue('foo'),
          KdbxKey('Bar'): PlainValue('bar'),
          KdbxKey('Baz'): PlainValue('baz'),
        },
      );
      List<String> entryKeys() =>
          entry.stringEntries.map((e) => e.key.key).toList();
      double top(String name) => tester.getTopLeft(fieldNamed(name)).dy;
      await type(tester, fieldNamed('Foo'), 'foo edited');
      await tester.tap(
        find.descendant(
          of: fieldNamed('Foo'),
          matching: find.byIcon(AppIcons.more),
        ),
      );
      await tester.pumpAndSettle();
      // The first custom field cannot move up.
      expect(
        tester
            .widget<PopupMenuItem<EntryAction>>(
              find.widgetWithText(
                PopupMenuItem<EntryAction>,
                loc.fieldMoveUp,
              ),
            )
            .enabled,
        isFalse,
      );
      await tester.tap(find.text(loc.fieldMoveDown));
      await tester.pumpAndSettle();
      expect(top('Bar'), lessThan(top('Foo')));
      expect(top('Foo'), lessThan(top('Baz')));
      expect(
        find.descendant(
          of: fieldNamed('Foo'),
          matching: find.text('foo edited'),
        ),
        findsOneWidget,
      );
      // Like every other edit, the move stays in the form until Save.
      expect(entryKeys(), ['Password', 'Title', 'Foo', 'Bar', 'Baz']);
      await save(tester);
      expect(bloc.saves, 1);
      expect(entryKeys(), ['Password', 'Title', 'Bar', 'Foo', 'Baz']);
      expect(textOf(entry, 'Foo'), 'foo edited');
      expect(textOf(entry, 'Bar'), 'bar');
      expect(textOf(entry, 'Baz'), 'baz');
    });

    testWidgets('the settings of a token stay where they are', (tester) async {
      final loc = AppLocalizationsEn();
      final entry = await pumpEntry(
        tester,
        extra: {
          KdbxKey('Foo'): PlainValue('foo'),
          KdbxTotp.settings: PlainValue('30;6'),
          KdbxKey('Bar'): PlainValue('bar'),
        },
      );
      await menu(tester, fieldNamed('Foo'), loc.fieldMoveDown);
      await tester.tap(
        find.descendant(
          of: fieldNamed(KdbxTotp.settings.key),
          matching: find.byIcon(AppIcons.more),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(loc.fieldPresent), findsOneWidget);
      expect(find.text(loc.fieldMoveUp), findsNothing);
      expect(
        find.descendant(
          of: fieldNamed(KdbxTotp.settings.key),
          matching: find.byType(EntryFieldDragHandle),
        ),
        findsNothing,
      );
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
      await save(tester);
      expect(entry.stringEntries.map((e) => e.key.key).toList(), [
        'Password',
        'Title',
        'Bar',
        KdbxTotp.settings.key,
        'Foo',
      ]);
      expect(textOf(entry, 'Foo'), 'foo');
      expect(textOf(entry, 'Bar'), 'bar');
    });

    testWidgets('a move alone counts as an edit and is saved', (tester) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(
        tester,
        bloc: bloc,
        extra: {
          KdbxKey('Foo'): PlainValue('foo'),
          KdbxKey('Bar'): PlainValue('bar'),
        },
      );
      expect(bloc.holding, isFalse);
      await menu(tester, fieldNamed('Bar'), AppLocalizationsEn().fieldMoveUp);
      expect(bloc.holding, isTrue);
      await save(tester);
      expect(bloc.saves, 1);
      expect(entry.stringEntries.map((e) => e.key.key).toList(), [
        'Password',
        'Title',
        'Bar',
        'Foo',
      ]);
    });

    testWidgets('renaming a custom field onto an empty default field keeps '
        'its value', (tester) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Login'): PlainValue('bob')},
      );
      // UserName is listed, empty, before the rename.
      expect(fieldNamed('UserName'), findsOneWidget);
      await rename(tester, field: fieldNamed('Login'), name: 'UserName');
      expect(
        find.descendant(of: fieldNamed('UserName'), matching: find.text('bob')),
        findsOneWidget,
      );
      await save(tester);
      expect(textOf(entry, 'UserName'), 'bob');
      expect(entry.getString(KdbxKey('Login')), isNull);
    });

    testWidgets('deleting an edited protected custom field removes it', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Secret'): ProtectedValue.fromString('s')},
      );
      final secret = fieldNamed('Secret');
      await tester.tap(
        find.descendant(
          of: secret,
          matching: find.byType(ObscuredEntryFieldEditor),
        ),
      );
      await tester.pump();
      await tester.pump();
      await type(tester, secret, 'changed');
      await delete(tester, secret);
      expect(secret, findsNothing);
      await save(tester);
      expect(allTexts(entry), isNot(contains('changed')));
      expect(entry.getString(KdbxKey('Secret')), isNull);
    });

    testWidgets('a pending edit survives renaming and is saved', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await rename(tester);
      await save(tester);
      expect(entry.getString(KdbxKey('Renamed'))!.getText(), 'changed');
      expect(entry.getString(KdbxKey('Renamed')), isA<ProtectedValue>());
    });

    testWidgets('a pending edit survives toggling protection and is saved', (
      tester,
    ) async {
      final entry = await pumpDetails(tester);
      await menu(tester, passwordField, AppLocalizationsEn().fieldUnprotect);
      await menu(tester, passwordField, AppLocalizationsEn().fieldProtect);
      await save(tester);
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'changed');
      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
    });

    Future<void> discardAndReopen(WidgetTester tester) async {
      await close(tester);
      final discard = find.text(
        AppLocalizationsEn().unsavedChangesDiscardActionLabel,
      );
      expect(discard, findsOneWidget);
      await tester.tap(discard);
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetails), findsNothing);
      expect(find.byType(EntryView), findsOneWidget);
      await edit(tester);
    }

    testWidgets('replacing a token updates the draft and Discard restores it', (
      tester,
    ) async {
      final writes = recordClipboard(tester);
      final time = DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true);
      await withClock(Clock.fixed(time), () async {
        final original = ProtectedValue.fromString(
          'otpauth://totp/test?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
        );
        final entry = await pumpEntry(
          tester,
          withShortcuts: true,
          extra: {KdbxKey('otp'): original},
        );
        expect(find.text('287082'), findsOneWidget);
        expect(
          find.text(AppLocalizationsEn().entryFormTypeCode),
          findsNothing,
        );
        await menu(
          tester,
          fieldNamed('otp'),
          AppLocalizationsEn().entryFormReplaceCode,
        );
        await tester.enterText(
          find.descendant(
            of: find.byType(SimplePromptDialog),
            matching: find.byType(TextField),
          ),
          'otpauth://totp/test?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'
          '&digits=8',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('94287082'), findsOneWidget);
        Actions.invoke(tester.element(fieldNamed('otp')), CopyTotpIntent());
        await tester.pumpAndSettle();
        expect(writes, ['94287082']);
        expect(entry.getString(KdbxKey('otp')), same(original));
        await discardAndReopen(tester);
        expect(find.text('287082'), findsOneWidget);
        expect(entry.getString(KdbxKey('otp')), same(original));
      });
    });

    Future<String?> copyField(WidgetTester tester, Finder field) async {
      final writes = recordClipboard(tester);
      final messenger = tester.binding.defaultBinaryMessenger;
      try {
        await menu(tester, field, AppLocalizationsEn().swipeCopyField);
        return writes.lastOrNull;
      } finally {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      }
    }

    Future<KdbxFile> secondCopy(WidgetTester tester, KdbxEntry entry) async {
      final copy = await tester.runAsync(() async {
        return KdbxFormat().read(
          await entry.file.save(),
          Credentials(ProtectedValue.fromString('asdf')),
        );
      });
      await tester.pumpAndSettle();
      return copy!;
    }

    testWidgets('reload of a permanent deletion keeps the draft copyable', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(tester, bloc: bloc);
      final other = await secondCopy(tester, entry);
      await editPassword(tester);
      other.deletePermanently(other.body.rootGroup.getAllEntries().single);
      entry.file.merge(other);
      await tester.pumpAndSettle();
      expect(entry.parent, isNull);
      expect(tester.takeException(), isNull);
      await save(tester);
      expect(bloc.saves, 0);
      expect(textOf(entry, 'Password'), 'original');
      expect(
        find.text(AppLocalizationsEn().entryDeletedElsewhere),
        findsWidgets,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(await copyField(tester, passwordField), 'changed');
      await close(tester);
      await tester.tap(
        find.text(AppLocalizationsEn().unsavedChangesDiscardActionLabel),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailsScreen), findsNothing);
      expect(entry.file.body.rootGroup.getAllEntries(), isEmpty);
    });

    testWidgets('reload of a deleted ancestor blocks saving its child', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(tester, bloc: bloc);
      final file = entry.file;
      final sub = KdbxGroup.create(
        ctx: file.ctx,
        parent: file.body.rootGroup,
        name: 'Sub',
      );
      file.body.rootGroup.addGroup(sub);
      file.move(entry, sub);
      await tester.pumpAndSettle();
      await type(tester, fieldNamed('Title'), 'draft title');
      file.deletePermanently(sub);
      await tester.pumpAndSettle();
      expect(entry.parent, same(sub));
      await save(tester);
      expect(bloc.saves, 0);
      expect(textOf(entry, 'Title'), 'title');
      expect(find.text('draft title'), findsOneWidget);
    });

    testWidgets('reload refreshes password copy without losing a typed title', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      final other = await secondCopy(tester, entry);
      await type(tester, fieldNamed('Title'), 'draft title');
      final remote = other.body.rootGroup.getAllEntries().single;
      remote.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('rotated'),
      );
      remote.times.lastModificationTime.set(
        entry.times.lastModificationTime.get()!.add(const Duration(minutes: 1)),
      );
      entry.file.merge(other);
      await tester.pumpAndSettle();
      expect(textOf(entry, 'Password'), 'rotated');
      expect(await copyField(tester, passwordField), 'rotated');
      expect(find.text('draft title'), findsOneWidget);
      await save(tester);
      expect(textOf(entry, 'Title'), 'draft title');
      expect(textOf(entry, 'Password'), 'rotated');
    });

    testWidgets('reload preserves a hidden local edit and blocks a conflict', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(tester, bloc: bloc);
      await editPassword(tester);
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('rotated'),
      );
      await tester.pumpAndSettle();
      expect(await copyField(tester, passwordField), 'changed');
      await save(tester);
      expect(
        find.text(AppLocalizationsEn().entryFieldConflict),
        findsOneWidget,
      );
      expect(bloc.saves, 0);
      expect(textOf(entry, 'Password'), 'rotated');
    });

    testWidgets('reload refreshes clean fields and resets their protection', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxKey('Custom'): PlainValue('visible')},
      );
      entry.setString(KdbxKey('Custom'), ProtectedValue.fromString('hidden'));
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('new password'),
      );
      await tester.pumpAndSettle();
      expectShowsNoText(fieldNamed('Custom'), 'visible');
      expectShowsNoText(fieldNamed('Custom'), 'hidden');
      expect(find.byType(ObscuredEntryFieldEditor), findsNWidgets(2));
      expect(await copyField(tester, passwordField), 'new password');
      await close(tester);
      expect(find.byType(EntryDetails), findsNothing);
      expect(find.byType(EntryView), findsOneWidget);
    });

    testWidgets('reload replaces the visible and copied TOTP immediately', (
      tester,
    ) async {
      await withClock(Clock.fixed(DateTime.utc(2019, 12, 31, 23)), () async {
        final seed = KdbxKey('TOTP Seed');
        final entry = await pumpEntry(
          tester,
          extra: {
            seed: ProtectedValue.fromString('3TBQAZ2XLJ54LTUMVVLJTPAST5TZANMF'),
          },
        );
        expect(find.text('059989'), findsOneWidget);
        entry.setString(
          seed,
          ProtectedValue.fromString('g33al2j6hqzvdjriwtwp4yhviu744ue4'),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('872187'), findsOneWidget);
        expect(await copyField(tester, fieldNamed('TOTP Seed')), '872187');
      });
    });

    testWidgets(
      'TrayTOTP digit change updates display and copy before the next tick',
      (tester) async {
        final writes = recordClipboard(tester);
        final instant = DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true);
        await withClock(Clock.fixed(instant), () async {
          final settings = KdbxKey('TOTP Settings');
          final entry = await pumpEntry(
            tester,
            withShortcuts: true,
            extra: {
              KdbxKey('TOTP Seed'): ProtectedValue.fromString(
                'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
              ),
              settings: ProtectedValue.fromString('30;6'),
            },
          );
          final token = find.byType(OtpFieldEntryEditor);
          expect(tester.widget<OtpFieldEntryEditor>(token).otpCode, '287082');

          // Rebuild after the settings change without advancing the timer.
          entry.setString(settings, ProtectedValue.fromString('30;8'));
          await tester.pump();
          await tester.pump();
          expect(tester.widget<OtpFieldEntryEditor>(token).otpCode, '94287082');
          Actions.invoke(tester.element(token), CopyTotpIntent());
          await tester.pump();
          expect(writes, ['94287082']);
        });
      },
    );

    testWidgets('reload of Tray settings alone refreshes the displayed code', (
      tester,
    ) async {
      final settings = KdbxKey('TOTP Settings');
      final entry = await pumpEntry(
        tester,
        extra: {
          KdbxKey('TOTP Seed'): ProtectedValue.fromString('MZXW6'),
          settings: ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
        },
      );
      final token = find.byType(OtpFieldEntryEditor);
      expect(token, findsNothing);
      // Simulate a reload without asking KDBX to compare invalid UTF-8.
      entry.removeString(settings);
      entry.setString(settings, ProtectedValue.fromString('45;8'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<OtpFieldEntryEditor>(token).period, 45);
      expect(tester.widget<OtpFieldEntryEditor>(token).otpCode, hasLength(8));
    });

    testWidgets('an edit survives a Save which fails, and can be saved again', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc()
        ..saveError = StorageException.unknown('offline');
      final entry = await pumpEntry(tester, bloc: bloc);
      await type(tester, fieldNamed('Title'), 'changed title');
      await save(tester);
      expect(bloc.saves, 1);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryView), findsOneWidget);
      expect(find.text('changed title'), findsOneWidget);
      expect(textOf(entry, 'Title'), 'changed title');
      bloc.saveError = null;
      await save(tester);
      expect(bloc.saves, 2);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('guard read-only Save keeps the draft discardable', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc()..writable = false;
      final entry = await pumpEntry(tester, bloc: bloc);
      await editPassword(tester);
      await rename(tester);
      await save(tester);
      expect(
        find.text(AppLocalizationsEn().databaseDoesNotSupportSaving),
        findsOneWidget,
      );
      expect(bloc.saves, 0);
      expect(textOf(entry, 'Password'), 'original');
      expect(textOf(entry, 'Renamed'), isNull);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(renamedField, findsOneWidget);
      await discardAndReopen(tester);
      expect(textOf(entry, 'Password'), 'original');
    });

    testWidgets(
      'guard rename destination added during editing without partial writes',
      (tester) async {
        final bloc = _FakeKdbxBloc();
        final entry = await pumpEntry(tester, bloc: bloc);
        await editPassword(tester);
        await rename(tester);
        await type(tester, fieldNamed('Title'), 'draft title');
        entry.setString(KdbxKey('Renamed'), PlainValue('from reload'));
        await tester.pumpAndSettle();
        await save(tester);
        expect(
          find.text(AppLocalizationsEn().entryFieldConflict),
          findsOneWidget,
        );
        expect(bloc.saves, 0);
        expect(textOf(entry, 'Password'), 'original');
        expect(textOf(entry, 'Renamed'), 'from reload');
        expect(textOf(entry, 'Title'), 'title');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('draft title'), findsOneWidget);
        expectShowsNoText(renamedField, 'changed');
        await discardAndReopen(tester);
        expect(textOf(entry, 'Renamed'), 'from reload');
      },
    );

    testWidgets('guard staged deletion against password rotation', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      await delete(tester, passwordField);
      entry.setString(
        KdbxKeyCommon.PASSWORD,
        ProtectedValue.fromString('rotated'),
      );
      await tester.pumpAndSettle();
      await save(tester);
      expect(
        find.text(AppLocalizationsEn().entryFieldConflict),
        findsOneWidget,
      );
      expect(textOf(entry, 'Password'), 'rotated');
    });

    testWidgets('guard typed edit against a protection-only change', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      await type(tester, fieldNamed('Title'), 'pending');
      entry.setString(KdbxKeyCommon.TITLE, ProtectedValue.fromString('title'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(
        find.text(AppLocalizationsEn().entryFieldConflict),
        findsOneWidget,
      );
      expect(textOf(entry, 'Title'), 'title');
      expect(entry.getString(KdbxKeyCommon.TITLE), isA<ProtectedValue>());
    });

    for (final type in EntrySelectionType.values) {
      testWidgets('guard split view switching via $type', (tester) async {
        final entry = await pumpEntry(tester, splitView: true);
        final other = KdbxEntry.create(entry.file, entry.file.body.rootGroup);
        other.setString(KdbxKeyCommon.TITLE, PlainValue('second'));
        entry.file.body.rootGroup.addEntry(other);
        await tester.pumpAndSettle();
        await rename(tester);
        PasswordList list() =>
            tester.widget<PasswordList>(find.byType(PasswordList));
        list().onEntrySelected(other, type);
        // A second selection while the prompt is open must not stack dialogs.
        list().onEntrySelected(other, type);
        await tester.pumpAndSettle();
        final discard = find.text(
          AppLocalizationsEn().unsavedChangesDiscardActionLabel,
        );
        expect(discard, findsOneWidget);
        final dialog = tester.element(find.byType(ConfirmDialog));
        await tester.tap(
          find.text(MaterialLocalizations.of(dialog).cancelButtonLabel),
        );
        await tester.pumpAndSettle();
        expect(list().selectedEntry, same(entry));
        expect(renamedField, findsOneWidget);
        list().onEntrySelected(other, type);
        await tester.pumpAndSettle();
        await tester.tap(discard);
        await tester.pumpAndSettle();
        expect(list().selectedEntry, same(other));
        expect(renamedField, findsNothing);
        expect(textOf(entry, 'Password'), 'original');
        expect(textOf(entry, 'Renamed'), isNull);
      });
    }

    Future<void> addCustomField(WidgetTester tester, String name) async {
      await tester.tap(find.byType(AddFieldButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(SimplePromptDialog),
          matching: find.byType(TextField),
        ),
        name,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    /// The fields of a synthetic passkey, with the older names and the origin.
    Map<KdbxKey, StringValue> passkeyFields({String username = 'jane'}) {
      final file = KdbxFormat().create(
        Credentials(ProtectedValue.fromString('asdf')),
        'passkey',
      );
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      KdbxPasskey.write(
        entry,
        generatePasskey(username: username),
        origin: 'https://login.example.com',
      );
      return {
        for (final field in entry.stringEntries) ...{
          field.key: field.value!,
        },
        KdbxPasskey.legacyCredentialId: entry.getString(
          KdbxPasskey.credentialId,
        )!,
        KdbxPasskey.legacyUsername: PlainValue(username),
      };
    }

    final listedPasskeyFields = find.byWidgetPredicate(
      (w) => w is EntryField && KdbxPasskey.isField(w.fieldKey),
    );

    testWidgets('a passkey shows its site and account but none of its fields', (
      tester,
    ) async {
      final fields = passkeyFields();
      final entry = await pumpEntry(
        tester,
        extra: {...fields, KdbxKey('Login'): PlainValue('bob')},
      );
      expect(find.byType(EntryPasskeyRow), findsOneWidget);
      expect(find.text(AppLocalizationsEn().entryPasskeyLabel), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('jane'), findsOneWidget);
      expect(listedPasskeyFields, findsNothing);
      expect(find.textContaining('PASSKEY'), findsNothing);
      expect(fieldNamed('Login'), findsOneWidget);

      // Saving another field leaves the hidden ones alone.
      await type(tester, fieldNamed('Login'), 'alice');
      await save(tester);
      expect(textOf(entry, 'Login'), 'alice');
      for (final field in fields.entries) {
        expect(
          entry.getString(field.key),
          field.value,
          reason: field.key.key,
        );
      }
    });

    testWidgets('a passkey without an account name shows its site', (
      tester,
    ) async {
      await pumpEntry(tester, extra: passkeyFields(username: ''));
      expect(find.text('example.com'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EntryPasskeyRow),
          matching: find.byType(Text),
        ),
        // The label and the site.
        findsNWidgets(2),
      );
    });

    testWidgets('an entry without a passkey has no passkey row', (
      tester,
    ) async {
      await pumpEntry(tester);
      expect(find.byType(EntryPasskeyRow), findsNothing);
      expect(passwordField, findsOneWidget);
    });

    for (final (description, value) in [
      ('incomplete', null),
      ('damaged', PlainValue('damaged key')),
      (
        'empty',
        PlainValue('-----BEGIN PRIVATE KEY-----END PRIVATE KEY-----'),
      ),
      (
        'undecodable',
        ProtectedValue.fromBinary(Uint8List.fromList([0xff])),
      ),
    ]) {
      testWidgets('an $description passkey shows a message and no fields', (
        tester,
      ) async {
        final fields = passkeyFields()..remove(KdbxPasskey.privateKey);
        if (value != null) {
          fields[KdbxPasskey.privateKey] = value;
        }
        await pumpEntry(tester, extra: fields);
        expect(
          find.text(AppLocalizationsEn().entryPasskeyUnreadable),
          findsOneWidget,
        );
        expect(listedPasskeyFields, findsNothing);
        expect(find.textContaining('damaged key'), findsNothing);
        expect(passwordField, findsOneWidget);
      });
    }

    Future<void> removePasskey(WidgetTester tester, String answer) async {
      await tester.tap(
        find.byTooltip(AppLocalizationsEn().entryPasskeyRemoveAction),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(AppLocalizationsEn().entryPasskeyRemoveTitle),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, answer));
      await tester.pumpAndSettle();
    }

    final passkeyRow = find.byType(EntryPasskeyRow);

    testWidgets('tapping a passkey explains it without changing the entry', (
      tester,
    ) async {
      final loc = AppLocalizationsEn();
      await pumpEntry(tester, extra: passkeyFields());
      // As large as the values of the other fields.
      final site = tester.widget<RichText>(
        find.descendant(
          of: find.text('example.com'),
          matching: find.byType(RichText),
        ),
      );
      final title = tester.widget<EditableText>(
        find.descendant(
          of: fieldNamed('Title'),
          matching: find.byType(EditableText),
        ),
      );
      expect(site.text.style?.fontSize, title.style.fontSize);

      await tester.tap(find.text('example.com'));
      await tester.pumpAndSettle();
      expect(find.text(loc.entryPasskeyInfoTitle), findsOneWidget);
      expect(
        find.text(loc.entryPasskeyInfoSite('example.com')),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text(loc.entryPasskeyInfoTitle), findsNothing);
      // Nothing changed, so leaving does not ask to discard.
      await close(tester);
      expect(find.byType(EntryDetails), findsNothing);
      expect(find.byType(EntryView), findsOneWidget);
    });

    testWidgets('a declined confirmation keeps the passkey', (tester) async {
      final entry = await pumpEntry(tester, extra: passkeyFields());
      await removePasskey(tester, 'Cancel');
      expect(passkeyRow, findsOneWidget);
      expect(KdbxPasskey.read(entry), isNotNull);
      // Nothing changed, so leaving does not ask to discard.
      await close(tester);
      expect(find.byType(EntryDetails), findsNothing);
      expect(find.byType(EntryView), findsOneWidget);
    });

    testWidgets('a removed passkey is kept until Save', (tester) async {
      final entry = await pumpEntry(tester, extra: passkeyFields());
      final remove = AppLocalizationsEn().entryPasskeyRemoveConfirm;
      await removePasskey(tester, remove);
      expect(passkeyRow, findsNothing);
      expect(KdbxPasskey.read(entry), isNotNull);

      await discardAndReopen(tester);
      expect(passkeyRow, findsOneWidget);

      await removePasskey(tester, remove);
      await save(tester);
      expect(passkeyRow, findsNothing);
      expect(
        entry.stringEntries.map((e) => e.key).where(KdbxPasskey.isField),
        isEmpty,
      );
      expect(textOf(entry, 'Password'), 'original');
    });

    testWidgets('an undecodable passkey can be removed', (tester) async {
      final entry = await pumpEntry(
        tester,
        extra: {
          ...passkeyFields(),
          KdbxPasskey.privateKey: ProtectedValue.fromBinary(
            Uint8List.fromList([0xff]),
          ),
        },
      );
      await removePasskey(
        tester,
        AppLocalizationsEn().entryPasskeyRemoveConfirm,
      );
      await save(tester);
      expect(passkeyRow, findsNothing);
      expect(KdbxPasskey.isPresent(entry), isFalse);
    });

    testWidgets('an origin left behind by another app can be removed', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: {KdbxPasskey.origin: PlainValue('https://login.example.com')},
      );
      expect(
        find.text(AppLocalizationsEn().entryPasskeyUnreadable),
        findsOneWidget,
      );
      await removePasskey(
        tester,
        AppLocalizationsEn().entryPasskeyRemoveConfirm,
      );
      await save(tester);
      expect(passkeyRow, findsNothing);
      expect(entry.getString(KdbxPasskey.origin), isNull);
    });

    testWidgets('a passkey field added elsewhere blocks a removal', (
      tester,
    ) async {
      final bloc = _FakeKdbxBloc();
      final entry = await pumpEntry(
        tester,
        extra: passkeyFields()..remove(KdbxPasskey.legacyUsername),
        bloc: bloc,
      );
      await removePasskey(
        tester,
        AppLocalizationsEn().entryPasskeyRemoveConfirm,
      );
      entry.setString(KdbxPasskey.legacyUsername, PlainValue('from reload'));
      await tester.pumpAndSettle();
      expect(passkeyRow, findsNothing);
      await save(tester);
      expect(
        find.text(AppLocalizationsEn().entryFieldConflict),
        findsOneWidget,
      );
      expect(bloc.saves, 0);
      expect(KdbxPasskey.read(entry)?.username, 'from reload');
    });

    testWidgets('the passkey row fits a narrow screen with large text', (
      tester,
    ) async {
      final entry = await pumpEntry(
        tester,
        extra: passkeyFields(username: 'a.long.account.name@mail.example.com'),
      );
      tester.view.physicalSize = const Size(320, 3000);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(passkeyRow).right, lessThanOrEqualTo(320));
      await tester.tap(find.text('example.com'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await removePasskey(
        tester,
        AppLocalizationsEn().entryPasskeyRemoveConfirm,
      );
      await save(tester);
      expect(KdbxPasskey.isPresent(entry), isFalse);
    });

    testWidgets('no field can take a passkey name and disappear', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      const name = 'kpex_passkey_username';
      final message = find.text(
        AppLocalizationsEn().entryFieldNameReservedPasskey,
      );
      await addCustomField(tester, name);
      expect(message, findsOneWidget);
      ScaffoldMessenger.of(
        tester.element(find.byType(EntryDetails)),
      ).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      await rename(tester, name: name);
      expect(message, findsOneWidget);
      expect(passwordField, findsOneWidget);
      expect(textOf(entry, 'Password'), 'original');
      expect(textOf(entry, name), isNull);
    });

    testWidgets('a new field stays local until Save', (tester) async {
      final entry = await pumpEntry(tester);
      await addCustomField(tester, 'Code');
      expect(fieldNamed('Code'), findsOneWidget);
      expect(textOf(entry, 'Code'), isNull);
      await discardAndReopen(tester);
      expect(fieldNamed('Code'), findsNothing);
      await addCustomField(tester, 'Code');
      await type(tester, fieldNamed('Code'), 'new value');
      await save(tester);
      expect(textOf(entry, 'Code'), 'new value');
    });

    testWidgets(
      'adding a duplicate field keeps the original and pending edit',
      (tester) async {
        final entry = await pumpDetails(tester);
        await addCustomField(tester, 'password');
        expect(
          find.text(AppLocalizationsEn().entryFieldNameInUse),
          findsOneWidget,
        );
        expect(textOf(entry, 'Password'), 'original');
        await save(tester);
        expect(textOf(entry, 'Password'), 'changed');
      },
    );

    testWidgets('Save preserves unrelated changes and starts a fresh draft', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      await rename(tester);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('updated elsewhere'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(textOf(entry, 'Title'), 'updated elsewhere');
      expect(textOf(entry, 'Password'), isNull);
      expect(textOf(entry, 'Renamed'), 'original');
      await edit(tester);
      await delete(tester, renamedField);
      await discardAndReopen(tester);
      expect(textOf(entry, 'Renamed'), 'original');
      expect(renamedField, findsOneWidget);
    });

    for (final action in ['rename', 'delete', 'unprotect']) {
      for (final editFirst in [false, true]) {
        testWidgets('discard $action with prior text edit = $editFirst', (
          tester,
        ) async {
          final entry = await pumpEntry(tester);
          await tester.runAsync(() => entry.file.save());
          await tester.pumpAndSettle();
          expect(entry.isDirty, isFalse);
          if (editFirst) {
            await editPassword(tester);
          }
          switch (action) {
            case 'rename':
              await rename(tester);
            case 'delete':
              await delete(tester, passwordField);
            case 'unprotect':
              await menu(
                tester,
                passwordField,
                AppLocalizationsEn().fieldUnprotect,
              );
          }
          await discardAndReopen(tester);
          expect(renamedField, findsNothing);
          expect(entry.isDirty, isFalse);
          expect(textOf(entry, 'Password'), 'original');
          expect(
            entry.getString(KdbxKeyCommon.PASSWORD),
            isA<ProtectedValue>(),
          );
          // A later vault save, even from a different screen, must be safe.
          final reopened = await tester.runAsync(() async {
            final file = await KdbxFormat().read(
              await entry.file.save(),
              Credentials(ProtectedValue.fromString('asdf')),
            );
            return file.body.rootGroup.getAllEntries().single;
          });
          expect(textOf(reopened!, 'Password'), 'original');
          expect(
            reopened.getString(KdbxKeyCommon.PASSWORD),
            isA<ProtectedValue>(),
          );
          expect(textOf(reopened, 'Renamed'), isNull);
        });
      }
    }

    testWidgets('discard keeps an unrelated update made outside the editor', (
      tester,
    ) async {
      final entry = await pumpEntry(tester);
      await rename(tester);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('updated elsewhere'));
      await tester.pumpAndSettle();
      expect(renamedField, findsOneWidget);
      await discardAndReopen(tester);
      expect(textOf(entry, 'Title'), 'updated elsewhere');
      expect(textOf(entry, 'Password'), 'original');
      expect(textOf(entry, 'Renamed'), isNull);
    });
  });
}
