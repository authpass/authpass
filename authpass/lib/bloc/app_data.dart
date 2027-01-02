import 'dart:convert';

import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/uuid_util.dart';
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';
import 'package:built_value/standard_json_plugin.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:file/local.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show Color, Locale;
import 'package:simple_json_persistence/simple_json_persistence.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

part 'app_data.g.dart';

final _logger = Logger('app_data');

enum OpenedFilesSourceType { Local, Url, CloudStorage, LocalWeb }

class SimpleEnumSerializer<T> extends PrimitiveSerializer<T> {
  SimpleEnumSerializer(this.enumValues);

  //  final Type type;
  final List<T> enumValues;

  @override
  T deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    assert(serialized is String);
    return enumValues.singleWhere((val) => val.toString() == serialized);
  }

  @override
  Object serialize(
    Serializers serializers,
    T object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    return object.toString();
  }

  @override
  Iterable<Type> get types => [T];

  @override
  String get wireName => T.toString();
}

/// What somebody did after creating a vault, and what they put off. See
/// `SetupProgress`.
abstract class VaultSetup implements Built<VaultSetup, VaultSetupBuilder> {
  factory VaultSetup([void Function(VaultSetupBuilder b) updates]) =
      _$VaultSetup;

  VaultSetup._();

  static Serializer<VaultSetup> get serializer => _$vaultSetupSerializer;

  DateTime get createdAt;

  /// Whether this was the first vault here. Only that one is counted.
  bool get isFirst;

  /// The name of the file in which it was created in the folder of AuthPass.
  String? get fileName;

  /// When a link to sign in was sent in order to save this vault in AuthPass
  /// Cloud. A link sent for something else must not lead there.
  DateTime? get cloudLinkSentAt;

  /// Names of `SetupTask` which were suggested.
  BuiltSet<String> get seen;

  /// Names of `SetupTask` which were done.
  BuiltSet<String> get done;

  /// Names of `SetupTask` which are not suggested any more.
  BuiltSet<String> get putOff;

  /// When something was put off last.
  DateTime? get putOffAt;

  /// When only a copy was saved in a second place.
  DateTime? get copySavedAt;

  /// Whether there was no other way than to type the master password right after
  /// creating the vault. Then having it on paper comes first.
  bool? get paperFirst;

  /// Since when the current master password is on paper.
  DateTime? get paperAt;

  /// How often somebody typed the master password when it was time to. See
  /// `Practise`.
  int? get practised;

  /// When to ask for it next.
  DateTime? get practiseAt;

  /// Whether nobody wants to be asked for it.
  bool? get practiseOff;

  /// After how many days it was counted last what is done.
  int? get checkedDays;

  @BuiltValueHook(initializeBuilder: true)
  static void _setDefaults(VaultSetupBuilder b) => b..isFirst = false;
}

abstract class OpenedFile implements Built<OpenedFile, OpenedFileBuilder> {
  factory OpenedFile([void Function(OpenedFileBuilder b) updates]) =
      _$OpenedFile;

  OpenedFile._();

  static Serializer<OpenedFile> get serializer => _$openedFileSerializer;

  static const SOURCE_CLOUD_STORAGE_ID = 'storageId'; // NON-NLS
  static const SOURCE_CLOUD_STORAGE_DATA = 'data'; // NON-NLS

  /// unique id to identify this open file across sessions.
  String get uuid;

  @BuiltValueField(compare: false)
  DateTime? get lastOpenedAt;

  OpenedFilesSourceType get sourceType;

  String get sourcePath;

  String get name;

  /// when the user to choose to store password behind biometric keystore
  /// we generate a (more or less) random name to store it into.
  String? get biometricStoreName;

  String? get macOsSecureBookmark;

  /// stores the identifier as returned by [FilePickerWritable]
  String? get filePickerIdentifier;

  int? get colorCode;

  /// Whether this database may be offered by the OS credential provider.
  ///
  /// Null means "never chosen", and defaults to on: a database that is open is
  /// offered. Opting out is explicit and is remembered as false, so this cannot
  /// silently turn itself back on for someone who switched it off.
  ///
  /// iOS uses [AutofillMirror] to share an encrypted copy and cache its
  /// key. Android filters the open vaults and the unlock picker in memory.
  bool? get autofillEnabled;

  /// The id of this file in the cloud storage with [storageId], or null if it
  /// is somewhere else.
  String? cloudFileId(String storageId) {
    if (sourceType != OpenedFilesSourceType.CloudStorage) {
      return null;
    }
    final source = json.decode(sourcePath) as Map<String, dynamic>;
    return source[SOURCE_CLOUD_STORAGE_ID] == storageId
        ? CloudStorageEntity.fromSimpleFileInfo(
            (source[SOURCE_CLOUD_STORAGE_DATA] as Map).cast<String, String?>(),
          ).id
        : null;
  }

  /// [autofillEnabled], with "never chosen" resolved. Read this, not the field.
  bool get autofillEnabledOrDefault => autofillEnabled ?? true;

  /// Only for a vault which was created here.
  VaultSetup? get setup;

  Color? get color => colorCode == null ? null : Color(colorCode!);

  // Android's document picker deletes the temporary file after each pick.
  // Compare the provider's document URI, including legacy bare identifiers.
  @NonNls
  static String? _documentUri(String? identifier) {
    if (identifier == null) {
      return null;
    }
    if (identifier.startsWith('content://')) {
      return identifier;
    }
    if (identifier.startsWith('{')) {
      try {
        final info = jsonDecode(identifier);
        if (info is Map<String, dynamic>) {
          for (final uri in [info['identifier'], info['uri']]) {
            if (uri is String && uri.startsWith('content://')) {
              return uri;
            }
          }
        }
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  /// Whether this is the document which Android calls [identifier].
  bool isAndroidDocument(String identifier) {
    final uri = _documentUri(identifier);
    return uri != null && uri == _documentUri(filePickerIdentifier);
  }

  /// Where iOS says the chosen file is. The picker makes a temporary copy with
  /// another name each time, so [sourcePath] does not tell.
  @NonNls
  static String? _fileUri(String? identifier) {
    if (identifier == null || !identifier.startsWith('{')) {
      return null;
    }
    try {
      final info = jsonDecode(identifier);
      if (info case {'uri': final String uri} when uri.startsWith('file://')) {
        return uri;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  bool isSameFileAs(OpenedFile other) {
    if (sourceType != other.sourceType) {
      return false;
    }
    if (sourceType == OpenedFilesSourceType.LocalWeb) {
      // The browser hides where a chosen file is, and two files can have the
      // same name. Each has its own copy in the browser.
      return other.uuid == uuid;
    }
    final uri =
        _documentUri(filePickerIdentifier) ?? _fileUri(filePickerIdentifier);
    final otherUri =
        _documentUri(other.filePickerIdentifier) ??
        _fileUri(other.filePickerIdentifier);
    if (uri != null && otherUri != null) {
      return uri == otherUri;
    }
    return other.sourcePath == sourcePath;
  }

  /// Whether this was chosen in the browser, but never saved there. The browser
  /// does not let us read the chosen file again, so it cannot be reopened.
  bool get _isUnsavedWebFile =>
      sourceType == OpenedFilesSourceType.LocalWeb &&
      !FileSourceWeb.isStored(uuid);

  static OpenedFile fromFileSource(
    FileSource fileSource,
    String? dbName, [
    void Function(OpenedFileBuilder b)? customize,
  ]) => OpenedFile(
    (b) {
      b.lastOpenedAt = clock.now().toUtc();
      b.uuid = fileSource.uuid;
      if (fileSource is FileSourceLocal) {
        b
          ..sourceType = OpenedFilesSourceType.Local
          ..sourcePath = fileSource.file.absolute.path
          ..macOsSecureBookmark = fileSource.macOsSecureBookmark
          ..filePickerIdentifier = fileSource.filePickerIdentifier
          ..name = dbName;
      } else if (fileSource is FileSourceWeb) {
        // A vault does not need to have a name.
        final name = dbName == null || dbName.isEmpty
            ? fileSource.displayName
            : dbName;
        b
          ..sourceType = OpenedFilesSourceType.LocalWeb
          ..sourcePath = fileSource.fileName ?? name
          ..name = name;
      } else if (fileSource is FileSourceUrl) {
        b
          ..sourceType = OpenedFilesSourceType.Url
          ..sourcePath = fileSource.url.toString()
          ..name = dbName;
      } else if (fileSource is FileSourceCloudStorage) {
        b
          ..sourceType = OpenedFilesSourceType.CloudStorage
          ..sourcePath = cloudSourcePath(fileSource)
          ..name = dbName;
      } else {
        throw ArgumentError.value(
          fileSource,
          'fileSource',
          'Unsupported file type ${fileSource.runtimeType}',
        );
      }
      if (customize != null) {
        customize(b);
      }
    },
  );

  /// The [sourcePath] of a vault in a cloud storage.
  static String cloudSourcePath(FileSourceCloudStorage source) => json.encode({
    SOURCE_CLOUD_STORAGE_ID: source.provider.id,
    SOURCE_CLOUD_STORAGE_DATA: source.fileInfo,
  });

  /// A vault stored in the browser of which only the [uuid] is known. It gets
  /// the [name] until it is opened, because its own is inside of it.
  static OpenedFile lostWebFile(String uuid, {required String name}) =>
      OpenedFile(
        (b) => b
          ..uuid = uuid
          ..sourceType = OpenedFilesSourceType.LocalWeb
          ..sourcePath = name
          ..name = name,
      );

  /// The id of its storage or account, or null if it is somewhere else.
  String? get cloudStorageId {
    if (sourceType != OpenedFilesSourceType.CloudStorage) {
      return null;
    }
    try {
      return switch (json.decode(sourcePath)) {
        {SOURCE_CLOUD_STORAGE_ID: final String id} => id,
        _ => null,
      };
    } on FormatException {
      // One broken vault must not hide all storages.
      return null;
    }
  }

  FileSource toFileSource(CloudStorageBloc cloudStorageBloc) {
    switch (sourceType) {
      case OpenedFilesSourceType.Local:
        return FileSourceLocal(
          (const LocalFileSystem()).file(sourcePath),
          macOsSecureBookmark: macOsSecureBookmark,
          filePickerIdentifier: filePickerIdentifier,
          uuid: uuid,
          databaseName: name,
        );
      case OpenedFilesSourceType.LocalWeb:
        return FileSourceWeb(
          databaseName: name,
          uuid: uuid,
          // The path of a database created here is only its name.
          fileName: sourcePath == name ? null : sourcePath,
        );
      case OpenedFilesSourceType.Url:
        return FileSourceUrl(
          Uri.parse(sourcePath),
          uuid: uuid,
          databaseName: name,
        );
      case OpenedFilesSourceType.CloudStorage:
        final sourceInfo = json.decode(sourcePath) as Map<String, dynamic>;
        // Never throw for an unknown storage: the other vaults in the list have
        // nothing to do with it.
        final provider = cloudStorageBloc.storageOfVault(
          sourceInfo[SOURCE_CLOUD_STORAGE_ID] as String? ?? CharConstants.empty,
        );
        return provider.toFileSourceFromFileInfo(
          (sourceInfo[SOURCE_CLOUD_STORAGE_DATA] as Map)
              .cast<String, String?>(),
          uuid: uuid,
          databaseName: name,
          initialCachedContent: null,
        );

      // default:
      //   throw ArgumentError.value(
      //       sourceType, 'sourceType', 'Unsupported value.');
    }
  }
}

enum AppDataTheme { dark, light }

abstract class AppData implements Built<AppData, AppDataBuilder>, HasToJson {
  factory AppData([void Function(AppDataBuilder b)? updates]) = _$AppData;

  AppData._();

  static Serializer<AppData> get serializer => _$appDataSerializer;

  static const manualUserTypeAdmin = 'admin'; // NON-NLS

  BuiltList<OpenedFile> get previousFiles;

  /// The [previousFiles] which can be opened again, the last one first.
  ///
  /// A file chosen in the browser appears as soon as it is saved there. Until
  /// then [previousFiles] keeps its record, because it can still be open.
  Iterable<OpenedFile> get recentFiles =>
      previousFiles.reversed.where((file) => !file._isUnsavedWebFile);

  /// Vaults stored in the browser which are missing in [previousFiles], for
  /// example because an older version hid them. After [AppDataBloc.refresh],
  /// because until then they can also come from another tab.
  Iterable<String> get lostWebUuids => FileSourceWeb.storedUuids.where(
    (uuid) => recentFileByUuid(uuid) == null,
  );

  /// The ids of the storages and accounts which a vault in the list needs.
  Set<String> get cloudStorageIds => {
    for (final file in previousFiles) ...{
      ?file.cloudStorageId,
    },
  };

  /// Whether nobody opened a vault here yet.
  bool get isFirstRun =>
      previousFiles.isEmpty && FileSourceWeb.storedUuids.isEmpty;

  int? get passwordGeneratorLength;

  BuiltSet<String> get passwordGeneratorCharacterSets;

  /// Whether new passwords are made of words.
  bool? get passwordGeneratorWords;

  /// How the last password was made, which is how the next one starts.
  PasswordRecipe get passwordRecipe {
    final sets = CharacterSet.characterSetFromIds(
      passwordGeneratorCharacterSets,
    );
    return PasswordRecipe(
      isWords: passwordGeneratorWords ?? false,
      length:
          passwordGeneratorLength?.clamp(
            PasswordRecipe.minLength,
            PasswordRecipe.maxLength,
          ) ??
          const PasswordRecipe().length,
      characterSets: sets.isEmpty ? PasswordRecipe.standardCharacterSets : sets,
    );
  }

  String? get manualUserType;

  DateTime? get firstLaunchedAt;

  /// Theme of the app, either light or dark (null means system default)
  AppDataTheme? get theme;

  ///UUid's of local Files whose warnings were dismissed
  BuiltList<String>? get dismissedBackupLocalFiles;

  bool? get dismissedAutofillSuggestion;

  /// Whether not to say again that Android can't use the passkeys of a vault.
  bool? get dismissedPasskeySuggestion;

  /// Whether somebody has seen that Android can offer to save logins.
  bool? get dismissedSaveLogins;

  /// When the change of the address at AuthPass Cloud was asked for which
  /// somebody knows about. Any other one is still to be shown.
  DateTime? get accountChangeSeenAt;

  /// Like [accountChangeSeenAt], for deleting the account.
  DateTime? get accountDeletionSeenAt;

  /// Whether not to say again that the account at AuthPass Cloud has an address
  /// whose mail arrives there.
  bool? get dismissedOwnMailAddress;

  double? get themeVisualDensity;

  double? get themeFontSizeFactor;

  bool? get diacOptIn;

  /// remember which build id was used, so we might be
  /// able to show a changelog in the future..
  int? get lastBuildId;

  /// Android only: disable screenshots, etc. (FLAG_SECURE)
  bool? get secureWindow;
  bool get secureWindowOrDefault => secureWindow ?? false;

  /// macOS only: minutes without input until AuthPass locks. -1 is never.
  /// Android keeps its own.
  int? get idleLockMinutes;
  IdleTimeout get idleTimeout => IdleTimeout.fromMinutes(idleLockMinutes);

  /// allows overriding system locale to a specific language.
  String? get localeOverride;
  Locale? get locale =>
      switch (localeOverride?.split(CharConstants.underScore)) {
        null => null,
        [final language] => Locale(language),
        final parts => Locale(parts[0], parts[1]),
      };

  /// whether to fetch icons for password entries with websites from
  /// the internet, instead of showing kdbx icons.
  bool? get fetchWebsiteIcons;

  /// whether to use cloud attachments.
  bool? get authPassCloudAttachments;
  bool get authPassCloudAttachmentsOrDefault =>
      authPassCloudAttachments ?? false;

  /// whether to register system wide global shortcuts.
  bool get systemWideShortcuts;

  /// Fields used for searching. By default all which are not hidden.
  /// Values must be comma separated or `*` for all fields.
  String? get searchFields;

  /// The step of creating the first vault which was on the screen last, a name
  /// of `OnboardingStep`. Only while usage statistics are shared.
  String? get onboardingStep;

  /// UUIDs of vaults which were closed or moved while their AutoFill copy could
  /// not be removed. The app tries again when it starts or comes back.
  BuiltSet<String>? get autofillCopiesToRemove;

  @BuiltValueHook(initializeBuilder: true)
  static void _setDefaults(AppDataBuilder b) => b..systemWideShortcuts = false;

  @override
  Map<String, dynamic> toJson() =>
      serializers.serialize(this) as Map<String, dynamic>;

  OpenedFile? recentFileByUuid(String uuid) {
    return previousFiles.firstWhereOrNull((f) => f.uuid == uuid);
  }

  /// The record of the same file as [source], which can have another UUID.
  OpenedFile? recentFileLike(FileSource source) {
    final file = OpenedFile.fromFileSource(source, source.displayName);
    return previousFiles.reversed.firstWhereOrNull(
      (other) => other.isSameFileAs(file),
    );
  }

  /// Quick Unlock credentials are keyed by this record's UUID. Keep it
  /// when Android supplies a fresh temporary copy of the same document.
  OpenedFile? recentAndroidDocument(String identifier) {
    final uri = OpenedFile._documentUri(identifier);
    if (uri == null) {
      return null;
    }
    return previousFiles.reversed.firstWhereOrNull(
      (file) =>
          file.sourceType == OpenedFilesSourceType.Local &&
          OpenedFile._documentUri(file.filePickerIdentifier) == uri,
    );
  }
}

@SerializersFor([
  AppData,
  OpenedFile,
  VaultSetup,
])
Serializers serializers =
    (_$serializers.toBuilder()
          ..add(
            SimpleEnumSerializer<OpenedFilesSourceType>(
              OpenedFilesSourceType.values,
            ),
          )
          ..add(SimpleEnumSerializer<AppDataTheme>(AppDataTheme.values))
          ..addPlugin(StandardJsonPlugin()))
        .build();

class AppDataBloc {
  AppDataBloc(this.env) {
    _init();
  }

  final Env env;

  final store = SimpleJsonPersistence.getForTypeWithDefault(
    (json) => serializers.deserializeWith(AppData.serializer, json)!,
    name: nonNls('AppData'),
    defaultCreator: () =>
        AppData((b) => b..firstLaunchedAt = clock.now().toUtc()),
    storeBackend: createStoreBackend(
      () async => (await PathUtils().getAppDataDirectory()).path,
    ),
  );

  static String createUuid() => UuidUtil.createUuid();

  Future<void> _init() async {
    await Future<dynamic>.delayed(const Duration(milliseconds: 100));
    final data = await store.load();
    final appInfo = await env.getAppInfo();
    if (data.firstLaunchedAt == null ||
        data.lastBuildId != appInfo.buildNumber) {
      await update(
        (b, data) => b
          ..lastBuildId = appInfo.buildNumber
          ..firstLaunchedAt ??= clock.now().toUtc(),
      );
    }
  }

  ///
  /// if [oldFile] is defined non-essential data (e.g. colorCode) is copied from it.
  Future<OpenedFile> openedFile(
    FileSource file, {
    required String? name,
    OpenedFile? oldFile,
    Color? defaultColor,
  }) async => await update((b, data) {
    final recentFile = data.recentFileByUuid(file.uuid) ?? oldFile;
    final colorCode =
        recentFile?.colorCode ?? oldFile?.colorCode ?? defaultColor?.toARGB32();
    // Carried like colorCode, and for the same reason: this record is built
    // fresh on every open, so anything not copied here is a setting the user
    // silently loses by closing the database. Autofill has to survive, or the
    // mirror stops being refreshed while the switch still reads as on.
    final autofillEnabled =
        recentFile?.autofillEnabled ?? oldFile?.autofillEnabled;
    // As it is now. [oldFile] is from when the vault was opened.
    final setup =
        (recentFile == null ? null : data.recentFileByUuid(recentFile.uuid))
            ?.setup;
    var openedFile = OpenedFile.fromFileSource(
      file,
      name,
      (b) => b
        ..colorCode = colorCode
        ..autofillEnabled = autofillEnabled
        ..setup = setup?.toBuilder(),
    );
    // Choosing an existing path through the system picker can give it a
    // new UUID. Preserve an exclusion before replacing its recent record.
    if (openedFile.autofillEnabledOrDefault &&
        data.previousFiles.any(
          (f) => f.isSameFileAs(openedFile) && !f.autofillEnabledOrDefault,
        )) {
      openedFile = openedFile.rebuild((b) => b.autofillEnabled = false);
    }
    if (openedFile.setup == null) {
      final same = data.previousFiles.firstWhereOrNull(
        (f) => f.setup != null && f.isSameFileAs(openedFile),
      );
      if (same != null) {
        openedFile = openedFile.rebuild((b) => b.setup.replace(same.setup!));
      }
    }
    _logger.finest('openedFile: $openedFile');
    if (setup != null && recentFile!.uuid != file.uuid) {
      // It goes with the vault. The file which is left behind can still be
      // opened, but nothing is suggested or counted for it.
      final old = data.previousFiles.indexWhere(
        (file) => file.uuid == recentFile.uuid,
      );
      b.previousFiles[old] = data.previousFiles[old].rebuild(
        (b) => b.setup = null,
      );
    }
    // TODO remove potential old storages?
    b.previousFiles.removeWhere((file) => file.isSameFileAs(openedFile));
    b.previousFiles.add(openedFile);
    return openedFile;
  });

  Future<AppData> load() => store.load();

  /// Each update starts with what the one before it stored.
  final _updateLock = Lock();

  Future<T> update<T>(
    T Function(AppDataBuilder builder, AppData data) updater,
  ) => _updateLock.synchronized(
    () async => await _update(
      kIsWeb ? await _loadFromBrowser() : await store.load(),
      updater,
    ),
  );

  /// Takes over what another tab has changed since. Only the web has tabs.
  Future<AppData> refresh() async {
    if (kIsWeb) {
      await _updateLock.synchronized(() async {
        final stored = await _loadFromBrowser();
        if (stored != await store.load()) {
          await store.save(stored);
        }
      });
    }
    return await store.load();
  }

  /// What the browser has stored now. Another tab can have changed it, but
  /// [store] only reads it once. Saving that would undo the changes of the
  /// other tab, and a vault saved there could no longer be found.
  Future<AppData> _loadFromBrowser() async {
    final cached = await store.load();
    try {
      final stored = await store.storeBackend.storeForFile(store.name);
      if (!await stored.exists()) {
        return cached;
      }
      final data = json.decode(await stored.load()) as Map<String, dynamic>;
      return store.fromJson(data);
    } catch (error, stackTrace) {
      // The error can quote the data, which has the names of the vaults.
      _logger.warning(
        'Unable to read the stored app data: ${error.runtimeType}',
        null,
        stackTrace,
      );
      return cached;
    }
  }

  Future<T> _update<T>(
    AppData appData,
    T Function(AppDataBuilder builder, AppData data) updater,
  ) async {
    late T ret;
    final newAppData = appData.rebuild((b) => ret = updater(b, appData));
    await store.save(newAppData);
    return ret;
  }

  Future<AppDataTheme?> updateNextTheme() async {
    final updated = await update((builder, data) {
      final nextTheme = data.theme == null
          ? AppDataTheme.light
          : data.theme == AppDataTheme.light
          ? AppDataTheme.dark
          : null;
      return builder.theme = nextTheme;
    });
    return updated;
  }
}

/// Changes the [VaultSetup] of a vault.
extension VaultSetups on AppDataBloc {
  /// Remembers that the vault with this [uuid] was created here.
  Future<void> startSetup(
    String uuid, {
    required bool isFirst,
    String? fileName,
  }) => _updateFile(
    uuid,
    (b) => b.setup
      ..createdAt = clock.now().toUtc()
      ..isFirst = isFirst
      ..fileName = fileName,
  );

  /// Does nothing for a vault which was not created here.
  Future<void> updateSetup(
    String uuid,
    void Function(VaultSetupBuilder b) updates,
  ) => _updateFile(uuid, (b) {
    if (b.build().setup != null) {
      updates(b.setup);
    }
  });

  /// The server of [source] has another address, and the vault was found there.
  Future<void> storePlace(FileSourceCloudStorage source) => _updateFile(
    source.uuid,
    (b) => b.sourcePath = OpenedFile.cloudSourcePath(source),
  );

  Future<void> _updateFile(
    String uuid,
    void Function(OpenedFileBuilder b) updates,
  ) => update((b, data) {
    final index = data.previousFiles.indexWhere((file) => file.uuid == uuid);
    if (index >= 0) {
      b.previousFiles[index] = data.previousFiles[index].rebuild(updates);
    }
  });
}
