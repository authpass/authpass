import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/new_passkey_request.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Channel the native credential provider talks to. Same name on iOS and
/// macOS.
const _channelName = 'design.codeux.authpass/autofill';

/// Entry point for the headless engine the credential provider extension
/// boots. There is no [runApp] — the native side renders everything, this only
/// answers questions about the vault.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AutofillVaultService().attach(const MethodChannel(_channelName));
}

/// Errors reported back over the channel. The native side maps these to user
/// facing screens, so keep them stable.
class AutofillErrors {
  static const noVault = 'NO_VAULT';
  static const staleKey = 'STALE_KEY';
  static const invalidKey = 'INVALID_KEY';
  static const notOpen = 'NOT_OPEN';
  static const failed = 'FAILED';
  static const noMatch = 'NO_MATCH';

  /// The site says that it knows a passkey which is stored here.
  static const registered = 'REGISTERED';

  /// The account has a passkey here which the site did not mention.
  static const exists = 'EXISTS';

  /// The site accepts none of the keys AuthPass creates.
  static const notSupported = 'NOT_SUPPORTED';
}

/// Holds the vaults the extension is currently working with.
///
/// [openVaults] takes every vault the user enabled, keyed by file uuid, so a
/// lookup can span them. The single-vault `openVault` remains for the memory
/// spike, which measures one file at a time.
class AutofillVaultService {
  /// The spike's single file. Kept separate from [_files] so the two entry
  /// points cannot interfere with each other's measurements.
  KdbxFile? _file;

  /// Vaults opened by [_openVaults], keyed by the manifest's file uuid.
  final Map<String, _OpenVault> _files = {};

  final _format = KdbxFormat();

  /// Parsing the suffix list costs a few milliseconds, so it happens once.
  final _matcher = CredentialMatcher.instance;

  void attach(MethodChannel channel) {
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'ping':
          return 'pong';
        case 'openVault':
          return await _openVault(_args(call));
        case 'listEntries':
          return _listEntries();
        case 'openVaults':
          return await _openVaults(_args(call));
        case 'matchEntries':
          return _matchEntries(_args(call));
        case 'searchEntries':
          return _searchEntries(_args(call));
        case 'fillEntry':
          return _fillEntry(_args(call));
        case 'fillCode':
          return _fillCode(_args(call));
        case 'insertableFields':
          return _insertableFields(_args(call));
        case 'textToInsert':
          return _textToInsert(_args(call));
        case 'matchPasskeys':
          return _matchPasskeys(_args(call));
        case 'signPasskey':
          return await _signPasskey(_args(call));
        case 'createPasskey':
          return await _createPasskey(_args(call));
        case 'credentialFor':
          final args = _args(call);
          final fileUuid = args['fileUuid'] as String?;
          return fileUuid == null
              // spike form: the single file opened by openVault.
              ? _credentialFor(args['uuid']! as String)
              : _credentialForIn(fileUuid, args['uuid']! as String);
        case 'close':
          _file = null;
          _files.clear();
          return null;
        default:
          throw MissingPluginException('unknown method ${call.method}');
      }
    });
  }

  Map<String, Object?> _args(MethodCall call) =>
      (call.arguments as Map<Object?, Object?>).cast<String, Object?>();

  /// Opens the mirrored vault with a key the app already derived.
  ///
  /// Argon2 never runs here; if [kdfFingerprint] no longer matches the file the
  /// app has to refresh the cached key.
  Future<Map<String, Object?>> _openVault(Map<String, Object?> args) async {
    final path = args['path']! as String;
    final transformedKey = args['transformedKey']! as Uint8List;
    final kdfFingerprint = args['kdfFingerprint']! as String;

    final file = File(path);
    if (!file.existsSync()) {
      throw PlatformException(
        code: AutofillErrors.noVault,
        message: 'no vault at $path',
      );
    }

    final stopwatch = Stopwatch()..start();
    try {
      _file = await _format.read(
        await file.readAsBytes(),
        TransformedKeyCredentials(
          transformedKey: transformedKey,
          kdfFingerprint: kdfFingerprint,
        ),
      );
    } on KdbxTransformedKeyStaleException catch (e) {
      throw PlatformException(
        code: AutofillErrors.staleKey,
        message: 'vault was saved elsewhere',
        details: e.toString(),
      );
    } on KdbxInvalidKeyException {
      throw PlatformException(
        code: AutofillErrors.invalidKey,
        message: 'cached key does not open this vault',
      );
    } catch (e) {
      throw PlatformException(
        code: AutofillErrors.failed,
        message: e.toString(),
      );
    }
    stopwatch.stop();

    return {
      'entryCount': _requireFile().body.rootGroup.getAllEntries().length,
      'elapsedMs': stopwatch.elapsedMilliseconds,
    };
  }

  /// Metadata only — no secrets cross the channel until one is picked.
  List<Map<String, Object?>> _listEntries() {
    return _requireFile().body.rootGroup
        .getAllEntries()
        .map(
          (entry) => {
            'uuid': entry.uuid.uuid,
            'label': entry.pickerLabel,
            'username': entry.shownUsername,
            'url': entry.shownUrl,
          },
        )
        .toList();
  }

  Map<String, Object?> _credentialFor(String uuid) {
    final entry = _requireFile().body.rootGroup.getAllEntries().firstWhere(
      (entry) => entry.uuid.uuid == uuid,
      orElse: () => throw PlatformException(
        code: AutofillErrors.failed,
        message: 'no entry $uuid',
      ),
    );
    return {
      'username': entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '',
      'password': entry.getString(KdbxKeyCommon.PASSWORD)?.getText() ?? '',
    };
  }

  KdbxFile _requireFile() {
    final file = _file;
    if (file == null) {
      throw PlatformException(
        code: AutofillErrors.notOpen,
        message: 'no vault open',
      );
    }
    return file;
  }

  // --- the real lookup path ---------------------------------------------------

  /// Opens every vault it is given, and reports on each one separately.
  ///
  /// One unopenable vault must not sink the others: a user with three
  /// databases, one of them saved on another device since the app last cached
  /// its key, should still be offered credentials from the other two. So a
  /// failure becomes a `status` on that vault rather than an exception.
  Future<List<Map<String, Object?>>> _openVaults(
    Map<String, Object?> args,
  ) async {
    final vaults = (args['vaults']! as List<Object?>)
        .map((v) => (v! as Map<Object?, Object?>).cast<String, Object?>())
        .toList();
    _files.clear();
    final results = <Map<String, Object?>>[];
    for (final vault in vaults) {
      final fileUuid = vault['fileUuid']! as String;
      final name = vault['name'] as String? ?? '';
      try {
        final file = await _read(vault);
        final waiting = await _readWaiting(vault, file);
        _files[fileUuid] = _OpenVault(name: name, file: file, waiting: waiting);
        results.add({
          'fileUuid': fileUuid,
          'status': 'open', // NON-NLS
          'entryCount': file.body.rootGroup.getAllEntries().length,
          'waiting': waiting.length,
        });
      } on PlatformException catch (e) {
        results.add({
          'fileUuid': fileUuid,
          'status': e.code,
          'message': e.message,
        });
      } catch (_) {
        // A damaged copy throws whatever the parser ran into. Without the
        // text, which may quote from the file.
        results.add({'fileUuid': fileUuid, 'status': AutofillErrors.failed});
      }
    }
    return results;
  }

  /// The new passkeys which the app has not added to [file] yet.
  Future<List<KdbxEntry>> _readWaiting(
    Map<String, Object?> vault,
    KdbxFile file,
  ) async {
    final entries = <KdbxEntry>[];
    for (final item in vault['waiting'] as List<Object?>? ?? const []) {
      final waiting = (item! as Map<Object?, Object?>).cast<String, Object?>();
      try {
        final entry = await WaitingPasskey.open(
          await File(waiting['path']! as String).readAsBytes(),
          secret: waiting['secret']! as Uint8List,
        );
        if (!WaitingPasskey.isIn(file, entry)) {
          entries.add(entry);
        }
      } catch (_) {
        // One damaged passkey must not hide the others.
      }
    }
    return entries;
  }

  Future<KdbxFile> _read(Map<String, Object?> vault) async {
    final path = vault['path']! as String;
    final Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      throw PlatformException(
        code: AutofillErrors.noVault,
        message: 'no vault at $path',
      );
    }
    try {
      return await _format.read(
        bytes,
        TransformedKeyCredentials(
          transformedKey: vault['transformedKey']! as Uint8List,
          kdfFingerprint: vault['kdfFingerprint']! as String,
        ),
      );
    } on KdbxTransformedKeyStaleException catch (e) {
      throw PlatformException(
        code: AutofillErrors.staleKey,
        message: 'vault was saved elsewhere',
        details: e.toString(),
      );
    } on KdbxInvalidKeyException {
      throw PlatformException(
        code: AutofillErrors.invalidKey,
        message: 'cached key does not open this vault',
      );
    }
  }

  /// The entries worth offering for [args.identifiers], best match first.
  ///
  /// Filtering happens here rather than natively, and that is the point: the
  /// phase 0 measurement spent 17 MB sending 5000 entries across the channel,
  /// against ~28 MB fixed for the vault itself. Only matches cross, and only
  /// their metadata — no password moves until one is chosen.
  ///
  /// With `codes`, only entries whose one-time code (TOTP) can be filled.
  List<Map<String, Object?>> _matchEntries(Map<String, Object?> args) {
    final limit = args['limit'] as int? ?? 50;

    final requests = _requests(args);
    if (requests.isEmpty) {
      return const [];
    }

    // Ranked across every vault at once. Ranking per vault and concatenating
    // would put a weak match from the first database above an exact one from
    // the second.
    final codes = args['codes'] == true;
    final ranked = _matcher
        .rank(
          requests,
          _candidates(),
          (candidate) => candidate.entry.autofillUrls,
        )
        // Afterwards, to read only the tokens of this site.
        .where((candidate) => _isOffered(candidate.entry, codes: codes));

    return [
      for (final candidate in ranked.take(limit)) ...[
        _describe(candidate, requests),
      ],
    ];
  }

  static bool _isOffered(KdbxEntry entry, {required bool codes}) => codes
      ? fillableToken(entry) != null
      : !KdbxPasskey.isWithoutPassword(entry) && !isTokenWithoutPassword(entry);

  List<CredentialRequest> _requests(Map<String, Object?> args) => [
    for (final identifier
        in (args['identifiers'] as List<Object?>? ?? [])
            .whereType<String>()) ...[
      // Apple hands over domains and urls; an android package name arrives
      // through the same door on the other platform.
      identifier.contains('://') || identifier.contains('.')
          ? CredentialRequest.web(identifier)
          : CredentialRequest.application(identifier),
    ],
  ].where((request) => !request.isEmpty).toList();

  /// Every entry that may be offered or filled.
  ///
  /// Deleted entries are skipped here as well as in the app's identity
  /// publishing, and both are needed: the QuickType bar is built from what the
  /// app registered, but opening the picker directly goes through this path
  /// and never consults it. Filtering only there left the bin reachable by the
  /// keyboard's key icon.
  List<_Candidate> _candidates() => [
    for (final vault in _files.entries) ...[
      for (final entry in vault.value.file.body.rootGroup.getAllEntries()) ...[
        if (!entry.isInRecycleBin()) ...[
          _Candidate(vault.key, vault.value.name, entry),
        ],
      ],
      for (final entry in vault.value.waiting) ...[
        _Candidate(vault.key, vault.value.name, entry),
      ],
    ],
  ];

  Map<String, Object?> _describe(
    _Candidate candidate,
    List<CredentialRequest> requests,
  ) => {
    'fileUuid': candidate.fileUuid,
    'fileName': candidate.fileName,
    'uuid': candidate.entry.uuid.uuid,
    'label': candidate.entry.pickerLabel,
    'username': candidate.entry.shownUsername,
    // The window must not say that there is none.
    if (candidate.entry.hasHiddenUsername) ...{'usernameHidden': true},
    'quality': _matcher.matchBest(requests, candidate.entry.autofillUrls)?.name,
  };

  // The keyboard and vault may encode the same accent differently. Avoid
  // loading the normalization tables for ASCII-only searches.
  String _searchText(String text) {
    final lower = text.toLowerCase();
    return lower.codeUnits.every((unit) => unit < 128)
        ? lower
        : unorm.nfc(lower);
  }

  List<String> _words(String query) => _searchText(
    query,
  ).split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

  /// Entries containing every word of the query, those for this site first.
  ///
  /// For a person looking for an entry that does not match the site, or an app
  /// that does not say who it is. Even an empty query only lists entries
  /// offered for the requested kind of credential.
  ///
  /// With `insertable`, those with anything that [_textToInsert] can insert.
  List<Map<String, Object?>> _searchEntries(Map<String, Object?> args) {
    final words = _words(args['query']! as String);
    final limit = args['limit'] as int? ?? 200;
    final requests = _requests(args);
    final codes = args['codes'] == true;
    final insertable = args['insertable'] == true;

    bool isOffered(KdbxEntry entry) => insertable
        ? _fieldsToInsert(entry).isNotEmpty
        : _isOffered(entry, codes: codes);

    bool contains(KdbxEntry entry) {
      if (words.isEmpty) {
        return true;
      }
      final text = [
        entry.shownTitle ?? '',
        _textOf(entry, KdbxKeyCommon.USER_NAME) ?? '',
        ...entry.autofillUrls,
      ].join('\n');
      return words.every(_searchText(text).contains);
    }

    final found = [
      for (final candidate in _candidates()) ...[
        if (contains(candidate.entry) && isOffered(candidate.entry)) ...[
          (label: candidate.entry.pickerLabel ?? '', candidate: candidate),
        ],
      ],
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    final rows = [
      for (final row in found) ...[_describe(row.candidate, requests)],
    ];
    return [
      ...rows.where((row) => row['quality'] != null),
      ...rows.where((row) => row['quality'] == null),
    ].take(limit).toList();
  }

  /// The user name and password to fill, both null if the entry has none.
  ///
  /// With `identifiers`, only if the entry still matches one of them. The
  /// suggestion was made earlier, and the entry may have changed since.
  Map<String, Object?> _fillEntry(Map<String, Object?> args) {
    final entry = _entryToFill(args);
    String? text(KdbxKey key) {
      final value = entry.getString(key)?.getText();
      return value == null || value.isEmpty ? null : value;
    }

    return {
      'username': text(KdbxKeyCommon.USER_NAME),
      'password': text(KdbxKeyCommon.PASSWORD),
    };
  }

  /// The current one-time code (TOTP) to fill, under the same rules as
  /// [_fillEntry]. The seed never leaves the vault.
  Map<String, Object?> _fillCode(Map<String, Object?> args) {
    final code = codeForFill(_entryToFill(args), DateTime.now());
    if (code == null) {
      throw PlatformException(code: AutofillErrors.noMatch);
    }
    return {'code': code};
  }

  static Iterable<_InsertableField> _fieldsToInsert(KdbxEntry entry) =>
      _InsertableField.values.where((field) => field.isIn(entry));

  /// The names of what can be inserted from one entry, without the secrets.
  Map<String, Object?> _insertableFields(Map<String, Object?> args) {
    final entry = _entryToFill(args);
    return {
      'fields': [
        for (final field in _fieldsToInsert(entry)) ...[field.name],
      ],
      'username': entry.shownUsername,
    };
  }

  /// One field of an entry, for any text field. The system doesn't say which
  /// website or app it belongs to, so the user chose the entry and the field.
  // AutoFill rule: insert-text (docs/autofill/rules.md)
  Map<String, Object?> _textToInsert(Map<String, Object?> args) {
    final field = _InsertableField.values.asNameMap()[args['field']];
    final text = field?.read(_entryToFill(args));
    if (text == null) {
      throw PlatformException(code: AutofillErrors.noMatch);
    }
    return {'text': text};
  }

  KdbxEntry _entryToFill(Map<String, Object?> args) {
    final fileUuid = args['fileUuid']! as String;
    final entryUuid = args['uuid']! as String;
    if (!_files.containsKey(fileUuid)) {
      throw PlatformException(code: AutofillErrors.notOpen);
    }
    final entry = _candidates()
        .where(
          (candidate) =>
              candidate.fileUuid == fileUuid &&
              candidate.entry.uuid.uuid == entryUuid,
        )
        .firstOrNull
        ?.entry;
    if (entry == null ||
        (args.containsKey('identifiers') &&
            _matcher.matchBest(_requests(args), entry.autofillUrls) == null)) {
      throw PlatformException(code: AutofillErrors.noMatch);
    }
    return entry;
  }

  /// The passkeys that can answer this sign-in, without anything secret.
  List<Map<String, Object?>> _matchPasskeys(Map<String, Object?> args) {
    final words = _words(args['query'] as String? ?? '');
    final rows = <Map<String, Object?>>[];
    for (final (candidate, passkey) in _passkeys(args)) {
      // Search the account here so a hidden name never crosses the channel.
      final entry = candidate.entry;
      final label = entry.pickerLabel ?? passkey.relyingParty;
      if (words.isNotEmpty) {
        final account = passkey.username.isNotEmpty
            ? passkey.username
            : entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '';
        final text = _searchText('$label\n$account');
        if (!words.every(text.contains)) {
          continue;
        }
      }
      rows.add({
        'fileUuid': candidate.fileUuid,
        'fileName': candidate.fileName,
        'uuid': entry.uuid.uuid,
        'label': label,
        'username': KdbxPasskey.shownUsername(entry),
        if (KdbxPasskey.hasHiddenUsername(entry)) ...{'usernameHidden': true},
        'credentialId': passkey.credentialId,
      });
    }
    return rows;
  }

  /// Signs in with the passkey of one entry.
  ///
  /// The native side must have verified the user for this very request: the
  /// answer tells the site so. The system has checked who is asking.
  Future<Map<String, Object?>> _signPasskey(Map<String, Object?> args) async {
    final fileUuid = args['fileUuid']! as String;
    final entryUuid = args['uuid']! as String;
    if (!_files.containsKey(fileUuid)) {
      throw PlatformException(code: AutofillErrors.notOpen);
    }
    final passkey = _passkeys(args)
        .where(
          (found) =>
              found.$1.fileUuid == fileUuid &&
              found.$1.entry.uuid.uuid == entryUuid,
        )
        .firstOrNull
        ?.$2;
    if (passkey == null) {
      throw PlatformException(code: AutofillErrors.noMatch);
    }
    final PasskeyAssertion assertion;
    try {
      assertion = await passkey.authenticate(
        rpId: args['rpId']! as String,
        clientDataHash: args['clientDataHash']! as Uint8List,
        userVerified: true,
      );
    } catch (_) {
      // Without the text, which may quote from the key.
      throw PlatformException(code: AutofillErrors.failed);
    }
    return {
      'credentialId': passkey.credentialId,
      'userHandle': passkey.userHandle,
      'authenticatorData': assertion.authenticatorData,
      'signature': assertion.signature,
    };
  }

  /// Creates a passkey for one vault, without writing anything.
  ///
  /// The native side must have verified the user for this very request, and it
  /// must store `sealed` and its `secret` before it answers the site. `sealed`
  /// is missing if the passkey is stored already.
  Future<Map<String, Object?>> _createPasskey(Map<String, Object?> args) async {
    final vault = _files[args['fileUuid']];
    if (vault == null) {
      throw PlatformException(code: AutofillErrors.notOpen);
    }
    try {
      final request = NewPasskeyRequest(
        rpId: args['rpId']! as String,
        userHandle: args['userHandle']! as Uint8List,
        username: args['username']! as String,
        algorithms: (args['algorithms']! as List<Object?>).cast<int>(),
        excluded: [
          // A dropped id could create a second passkey for an account.
          for (final id in args['excluded']! as List<Object?>) ...[
            id! as Uint8List,
          ],
        ],
      );
      final known = _passkeys({
        'rpId': request.rpId,
        'allowed': const <Object?>[],
      }).toList();
      if (known.any((found) => request.excludes(found.$2))) {
        throw PlatformException(code: AutofillErrors.registered);
      }
      for (final (candidate, passkey) in known) {
        if (!request.isSameAccount(passkey)) {
          continue;
        }
        // AutoFill rule: passkey-retry (docs/autofill/rules.md)
        if (candidate.fileUuid != args['fileUuid'] ||
            !KdbxPasskey.isRetry(
              candidate.entry,
              origin: _createdAt,
              now: DateTime.now(),
            )) {
          throw PlatformException(code: AutofillErrors.exists);
        }
        return await _created(passkey, candidate.fileUuid, candidate.entry);
      }
      final passkey = request.generate(
        username: NewPasskeyRequest.cleanName(request.username),
      );
      final (sealed, entry) = await WaitingPasskey.seal(
        passkey,
        vault: vault.file,
        secret: args['secret']! as Uint8List,
        origin: _createdAt,
      );
      return {
        ...await _created(passkey, args['fileUuid']! as String, entry),
        'sealed': sealed,
      };
    } on PlatformException {
      rethrow;
    } on PasskeyNotSupportedException {
      throw PlatformException(code: AutofillErrors.notSupported);
    } catch (_) {
      // Without the text, which may quote from the request.
      throw PlatformException(code: AutofillErrors.failed);
    }
  }

  /// The site itself is all iOS says about who asks.
  static const _createdAt = 'ios';

  Future<Map<String, Object?>> _created(
    Passkey passkey,
    String fileUuid,
    KdbxEntry entry,
  ) async => {
    'fileUuid': fileUuid,
    'uuid': entry.uuid.uuid,
    'username': KdbxPasskey.suggestionName(
      entry,
      fallback: entry.shownTitle ?? passkey.relyingParty,
    ),
    'credentialId': passkey.credentialId,
    'attestationObject': (await passkey.register(
      userVerified: true,
    )).attestationObject,
  };

  /// The passkeys of `rpId`. `allowed` holds the credential ids the site
  /// accepts, and is empty if it accepts any.
  Iterable<(_Candidate, Passkey)> _passkeys(Map<String, Object?> args) sync* {
    final rpId = args['rpId']! as String;
    // A dropped id could turn a short list into "any passkey".
    final allowed = [
      for (final id in args['allowed']! as List<Object?>) ...[id! as Uint8List],
    ];
    for (final candidate in _candidates()) {
      final Passkey? passkey;
      try {
        // Read the private key only for the requesting site.
        if (candidate.entry.getString(KdbxPasskey.relyingParty)?.getText() !=
            rpId) {
          continue;
        }
        passkey = KdbxPasskey.read(candidate.entry);
      } catch (_) {
        // One damaged passkey must not hide the others.
        continue;
      }
      if (passkey != null && passkey.matches(rpId, allowed: allowed)) {
        yield (candidate, passkey);
      }
    }
  }

  Map<String, Object?> _credentialForIn(String fileUuid, String entryUuid) {
    final vault = _files[fileUuid];
    if (vault == null) {
      throw PlatformException(
        code: AutofillErrors.notOpen,
        message: 'vault $fileUuid is not open',
      );
    }
    final entry = vault.file.body.rootGroup.getAllEntries().firstWhere(
      (entry) => entry.uuid.uuid == entryUuid,
      orElse: () => throw PlatformException(
        code: AutofillErrors.failed,
        message: 'no entry $entryUuid',
      ),
    );
    return {
      'username': entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '',
      'password': entry.getString(KdbxKeyCommon.PASSWORD)?.getText() ?? '',
    };
  }
}

// AutoFill rule: protected-names (docs/autofill/rules.md)
extension _PickerFields on KdbxEntry {
  // KdbxEntry.label can stringify a protected value as its digest.
  String? get pickerLabel => shownTitle ?? shownUrl;

  String? get shownUrl {
    final url = getString(KdbxKeyCommon.URL);
    final text = url is PlainValue ? url.getText() : null;
    return text == null || text.trim().isEmpty ? null : text;
  }
}

/// What can be inserted, in the order of the list. The names cross the channel,
/// see InsertTextViewController.swift.
enum _InsertableField {
  username,
  password,
  code;

  bool isIn(KdbxEntry entry) => switch (this) {
    username => _isFilled(entry, KdbxKeyCommon.USER_NAME),
    password => _isFilled(entry, KdbxKeyCommon.PASSWORD),
    code => fillableToken(entry) != null,
  };

  /// Decrypts nothing, as this runs for every entry.
  static bool _isFilled(KdbxEntry entry, KdbxKey key) =>
      switch (entry.getString(key)) {
        null => false,
        final ProtectedValue value => value.valueLength > 0,
        final value => value.getText()?.isNotEmpty ?? false,
      };

  /// Null if [entry] has none.
  String? read(KdbxEntry entry) => switch (this) {
    username => _textOf(entry, KdbxKeyCommon.USER_NAME),
    password => _textOf(entry, KdbxKeyCommon.PASSWORD),
    code => codeForFill(entry, DateTime.now()),
  };
}

/// Null if the field is missing, empty or damaged. One damaged entry must not
/// hide the others.
String? _textOf(KdbxEntry entry, KdbxKey key) {
  try {
    final text = entry.getString(key)?.getText();
    return text == null || text.isEmpty ? null : text;
  } on FormatException {
    return null;
  }
}

class _OpenVault {
  _OpenVault({required this.name, required this.file, required this.waiting});

  final String name;
  final KdbxFile file;

  /// New passkeys which belong to [file] but are not in it yet.
  final List<KdbxEntry> waiting;
}

class _Candidate {
  _Candidate(this.fileUuid, this.fileName, this.entry);

  final String fileUuid;
  final String fileName;
  final KdbxEntry entry;
}
