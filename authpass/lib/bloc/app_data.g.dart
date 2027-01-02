// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_data.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

Serializers _$serializers =
    (Serializers().toBuilder()
          ..add(AppData.serializer)
          ..add(OpenedFile.serializer)
          ..add(VaultSetup.serializer)
          ..addBuilderFactory(
            const FullType(BuiltList, const [const FullType(OpenedFile)]),
            () => ListBuilder<OpenedFile>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltSet, const [const FullType(String)]),
            () => SetBuilder<String>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltList, const [const FullType(String)]),
            () => ListBuilder<String>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltSet, const [const FullType(String)]),
            () => SetBuilder<String>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltSet, const [const FullType(String)]),
            () => SetBuilder<String>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltSet, const [const FullType(String)]),
            () => SetBuilder<String>(),
          )
          ..addBuilderFactory(
            const FullType(BuiltSet, const [const FullType(String)]),
            () => SetBuilder<String>(),
          ))
        .build();
Serializer<VaultSetup> _$vaultSetupSerializer = _$VaultSetupSerializer();
Serializer<OpenedFile> _$openedFileSerializer = _$OpenedFileSerializer();
Serializer<AppData> _$appDataSerializer = _$AppDataSerializer();

class _$VaultSetupSerializer implements StructuredSerializer<VaultSetup> {
  @override
  final Iterable<Type> types = const [VaultSetup, _$VaultSetup];
  @override
  final String wireName = 'VaultSetup';

  @override
  Iterable<Object?> serialize(
    Serializers serializers,
    VaultSetup object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = <Object?>[
      'createdAt',
      serializers.serialize(
        object.createdAt,
        specifiedType: const FullType(DateTime),
      ),
      'isFirst',
      serializers.serialize(
        object.isFirst,
        specifiedType: const FullType(bool),
      ),
      'seen',
      serializers.serialize(
        object.seen,
        specifiedType: const FullType(BuiltSet, const [const FullType(String)]),
      ),
      'done',
      serializers.serialize(
        object.done,
        specifiedType: const FullType(BuiltSet, const [const FullType(String)]),
      ),
      'putOff',
      serializers.serialize(
        object.putOff,
        specifiedType: const FullType(BuiltSet, const [const FullType(String)]),
      ),
    ];
    Object? value;
    value = object.fileName;
    if (value != null) {
      result
        ..add('fileName')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.cloudLinkSentAt;
    if (value != null) {
      result
        ..add('cloudLinkSentAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.putOffAt;
    if (value != null) {
      result
        ..add('putOffAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.copySavedAt;
    if (value != null) {
      result
        ..add('copySavedAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.paperFirst;
    if (value != null) {
      result
        ..add('paperFirst')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.paperAt;
    if (value != null) {
      result
        ..add('paperAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.practised;
    if (value != null) {
      result
        ..add('practised')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    value = object.practiseAt;
    if (value != null) {
      result
        ..add('practiseAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.practiseOff;
    if (value != null) {
      result
        ..add('practiseOff')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.checkedDays;
    if (value != null) {
      result
        ..add('checkedDays')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    return result;
  }

  @override
  VaultSetup deserialize(
    Serializers serializers,
    Iterable<Object?> serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = VaultSetupBuilder();

    final iterator = serialized.iterator;
    while (iterator.moveNext()) {
      final key = iterator.current! as String;
      iterator.moveNext();
      final Object? value = iterator.current;
      switch (key) {
        case 'createdAt':
          result.createdAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )!
                  as DateTime;
          break;
        case 'isFirst':
          result.isFirst =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )!
                  as bool;
          break;
        case 'fileName':
          result.fileName =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'cloudLinkSentAt':
          result.cloudLinkSentAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'seen':
          result.seen.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltSet, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltSet<Object?>,
          );
          break;
        case 'done':
          result.done.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltSet, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltSet<Object?>,
          );
          break;
        case 'putOff':
          result.putOff.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltSet, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltSet<Object?>,
          );
          break;
        case 'putOffAt':
          result.putOffAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'copySavedAt':
          result.copySavedAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'paperFirst':
          result.paperFirst =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'paperAt':
          result.paperAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'practised':
          result.practised =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
        case 'practiseAt':
          result.practiseAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'practiseOff':
          result.practiseOff =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'checkedDays':
          result.checkedDays =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
      }
    }

    return result.build();
  }
}

class _$OpenedFileSerializer implements StructuredSerializer<OpenedFile> {
  @override
  final Iterable<Type> types = const [OpenedFile, _$OpenedFile];
  @override
  final String wireName = 'OpenedFile';

  @override
  Iterable<Object?> serialize(
    Serializers serializers,
    OpenedFile object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = <Object?>[
      'uuid',
      serializers.serialize(object.uuid, specifiedType: const FullType(String)),
      'sourceType',
      serializers.serialize(
        object.sourceType,
        specifiedType: const FullType(OpenedFilesSourceType),
      ),
      'sourcePath',
      serializers.serialize(
        object.sourcePath,
        specifiedType: const FullType(String),
      ),
      'name',
      serializers.serialize(object.name, specifiedType: const FullType(String)),
    ];
    Object? value;
    value = object.lastOpenedAt;
    if (value != null) {
      result
        ..add('lastOpenedAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.biometricStoreName;
    if (value != null) {
      result
        ..add('biometricStoreName')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.macOsSecureBookmark;
    if (value != null) {
      result
        ..add('macOsSecureBookmark')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.filePickerIdentifier;
    if (value != null) {
      result
        ..add('filePickerIdentifier')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.colorCode;
    if (value != null) {
      result
        ..add('colorCode')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    value = object.autofillEnabled;
    if (value != null) {
      result
        ..add('autofillEnabled')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.setup;
    if (value != null) {
      result
        ..add('setup')
        ..add(
          serializers.serialize(
            value,
            specifiedType: const FullType(VaultSetup),
          ),
        );
    }
    return result;
  }

  @override
  OpenedFile deserialize(
    Serializers serializers,
    Iterable<Object?> serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = OpenedFileBuilder();

    final iterator = serialized.iterator;
    while (iterator.moveNext()) {
      final key = iterator.current! as String;
      iterator.moveNext();
      final Object? value = iterator.current;
      switch (key) {
        case 'uuid':
          result.uuid =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )!
                  as String;
          break;
        case 'lastOpenedAt':
          result.lastOpenedAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'sourceType':
          result.sourceType =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(OpenedFilesSourceType),
                  )!
                  as OpenedFilesSourceType;
          break;
        case 'sourcePath':
          result.sourcePath =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )!
                  as String;
          break;
        case 'name':
          result.name =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )!
                  as String;
          break;
        case 'biometricStoreName':
          result.biometricStoreName =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'macOsSecureBookmark':
          result.macOsSecureBookmark =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'filePickerIdentifier':
          result.filePickerIdentifier =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'colorCode':
          result.colorCode =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
        case 'autofillEnabled':
          result.autofillEnabled =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'setup':
          result.setup.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(VaultSetup),
                )!
                as VaultSetup,
          );
          break;
      }
    }

    return result.build();
  }
}

class _$AppDataSerializer implements StructuredSerializer<AppData> {
  @override
  final Iterable<Type> types = const [AppData, _$AppData];
  @override
  final String wireName = 'AppData';

  @override
  Iterable<Object?> serialize(
    Serializers serializers,
    AppData object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = <Object?>[
      'previousFiles',
      serializers.serialize(
        object.previousFiles,
        specifiedType: const FullType(BuiltList, const [
          const FullType(OpenedFile),
        ]),
      ),
      'passwordGeneratorCharacterSets',
      serializers.serialize(
        object.passwordGeneratorCharacterSets,
        specifiedType: const FullType(BuiltSet, const [const FullType(String)]),
      ),
      'systemWideShortcuts',
      serializers.serialize(
        object.systemWideShortcuts,
        specifiedType: const FullType(bool),
      ),
    ];
    Object? value;
    value = object.passwordGeneratorLength;
    if (value != null) {
      result
        ..add('passwordGeneratorLength')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    value = object.passwordGeneratorWords;
    if (value != null) {
      result
        ..add('passwordGeneratorWords')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.manualUserType;
    if (value != null) {
      result
        ..add('manualUserType')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.firstLaunchedAt;
    if (value != null) {
      result
        ..add('firstLaunchedAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.theme;
    if (value != null) {
      result
        ..add('theme')
        ..add(
          serializers.serialize(
            value,
            specifiedType: const FullType(AppDataTheme),
          ),
        );
    }
    value = object.dismissedBackupLocalFiles;
    if (value != null) {
      result
        ..add('dismissedBackupLocalFiles')
        ..add(
          serializers.serialize(
            value,
            specifiedType: const FullType(BuiltList, const [
              const FullType(String),
            ]),
          ),
        );
    }
    value = object.dismissedAutofillSuggestion;
    if (value != null) {
      result
        ..add('dismissedAutofillSuggestion')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.dismissedPasskeySuggestion;
    if (value != null) {
      result
        ..add('dismissedPasskeySuggestion')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.dismissedSaveLogins;
    if (value != null) {
      result
        ..add('dismissedSaveLogins')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.accountChangeSeenAt;
    if (value != null) {
      result
        ..add('accountChangeSeenAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.accountDeletionSeenAt;
    if (value != null) {
      result
        ..add('accountDeletionSeenAt')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(DateTime)),
        );
    }
    value = object.dismissedOwnMailAddress;
    if (value != null) {
      result
        ..add('dismissedOwnMailAddress')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.themeVisualDensity;
    if (value != null) {
      result
        ..add('themeVisualDensity')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(double)),
        );
    }
    value = object.themeFontSizeFactor;
    if (value != null) {
      result
        ..add('themeFontSizeFactor')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(double)),
        );
    }
    value = object.diacOptIn;
    if (value != null) {
      result
        ..add('diacOptIn')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.lastBuildId;
    if (value != null) {
      result
        ..add('lastBuildId')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    value = object.secureWindow;
    if (value != null) {
      result
        ..add('secureWindow')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.idleLockMinutes;
    if (value != null) {
      result
        ..add('idleLockMinutes')
        ..add(serializers.serialize(value, specifiedType: const FullType(int)));
    }
    value = object.localeOverride;
    if (value != null) {
      result
        ..add('localeOverride')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.fetchWebsiteIcons;
    if (value != null) {
      result
        ..add('fetchWebsiteIcons')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.authPassCloudAttachments;
    if (value != null) {
      result
        ..add('authPassCloudAttachments')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(bool)),
        );
    }
    value = object.searchFields;
    if (value != null) {
      result
        ..add('searchFields')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.onboardingStep;
    if (value != null) {
      result
        ..add('onboardingStep')
        ..add(
          serializers.serialize(value, specifiedType: const FullType(String)),
        );
    }
    value = object.autofillCopiesToRemove;
    if (value != null) {
      result
        ..add('autofillCopiesToRemove')
        ..add(
          serializers.serialize(
            value,
            specifiedType: const FullType(BuiltSet, const [
              const FullType(String),
            ]),
          ),
        );
    }
    return result;
  }

  @override
  AppData deserialize(
    Serializers serializers,
    Iterable<Object?> serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = AppDataBuilder();

    final iterator = serialized.iterator;
    while (iterator.moveNext()) {
      final key = iterator.current! as String;
      iterator.moveNext();
      final Object? value = iterator.current;
      switch (key) {
        case 'previousFiles':
          result.previousFiles.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltList, const [
                    const FullType(OpenedFile),
                  ]),
                )!
                as BuiltList<Object?>,
          );
          break;
        case 'passwordGeneratorLength':
          result.passwordGeneratorLength =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
        case 'passwordGeneratorCharacterSets':
          result.passwordGeneratorCharacterSets.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltSet, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltSet<Object?>,
          );
          break;
        case 'passwordGeneratorWords':
          result.passwordGeneratorWords =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'manualUserType':
          result.manualUserType =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'firstLaunchedAt':
          result.firstLaunchedAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'theme':
          result.theme =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(AppDataTheme),
                  )
                  as AppDataTheme?;
          break;
        case 'dismissedBackupLocalFiles':
          result.dismissedBackupLocalFiles.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltList, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltList<Object?>,
          );
          break;
        case 'dismissedAutofillSuggestion':
          result.dismissedAutofillSuggestion =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'dismissedPasskeySuggestion':
          result.dismissedPasskeySuggestion =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'dismissedSaveLogins':
          result.dismissedSaveLogins =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'accountChangeSeenAt':
          result.accountChangeSeenAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'accountDeletionSeenAt':
          result.accountDeletionSeenAt =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(DateTime),
                  )
                  as DateTime?;
          break;
        case 'dismissedOwnMailAddress':
          result.dismissedOwnMailAddress =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'themeVisualDensity':
          result.themeVisualDensity =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(double),
                  )
                  as double?;
          break;
        case 'themeFontSizeFactor':
          result.themeFontSizeFactor =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(double),
                  )
                  as double?;
          break;
        case 'diacOptIn':
          result.diacOptIn =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'lastBuildId':
          result.lastBuildId =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
        case 'secureWindow':
          result.secureWindow =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'idleLockMinutes':
          result.idleLockMinutes =
              serializers.deserialize(value, specifiedType: const FullType(int))
                  as int?;
          break;
        case 'localeOverride':
          result.localeOverride =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'fetchWebsiteIcons':
          result.fetchWebsiteIcons =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'authPassCloudAttachments':
          result.authPassCloudAttachments =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )
                  as bool?;
          break;
        case 'systemWideShortcuts':
          result.systemWideShortcuts =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(bool),
                  )!
                  as bool;
          break;
        case 'searchFields':
          result.searchFields =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'onboardingStep':
          result.onboardingStep =
              serializers.deserialize(
                    value,
                    specifiedType: const FullType(String),
                  )
                  as String?;
          break;
        case 'autofillCopiesToRemove':
          result.autofillCopiesToRemove.replace(
            serializers.deserialize(
                  value,
                  specifiedType: const FullType(BuiltSet, const [
                    const FullType(String),
                  ]),
                )!
                as BuiltSet<Object?>,
          );
          break;
      }
    }

    return result.build();
  }
}

class _$VaultSetup extends VaultSetup {
  @override
  final DateTime createdAt;
  @override
  final bool isFirst;
  @override
  final String? fileName;
  @override
  final DateTime? cloudLinkSentAt;
  @override
  final BuiltSet<String> seen;
  @override
  final BuiltSet<String> done;
  @override
  final BuiltSet<String> putOff;
  @override
  final DateTime? putOffAt;
  @override
  final DateTime? copySavedAt;
  @override
  final bool? paperFirst;
  @override
  final DateTime? paperAt;
  @override
  final int? practised;
  @override
  final DateTime? practiseAt;
  @override
  final bool? practiseOff;
  @override
  final int? checkedDays;

  factory _$VaultSetup([void Function(VaultSetupBuilder)? updates]) =>
      (VaultSetupBuilder()..update(updates))._build();

  _$VaultSetup._({
    required this.createdAt,
    required this.isFirst,
    this.fileName,
    this.cloudLinkSentAt,
    required this.seen,
    required this.done,
    required this.putOff,
    this.putOffAt,
    this.copySavedAt,
    this.paperFirst,
    this.paperAt,
    this.practised,
    this.practiseAt,
    this.practiseOff,
    this.checkedDays,
  }) : super._();
  @override
  VaultSetup rebuild(void Function(VaultSetupBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  VaultSetupBuilder toBuilder() => VaultSetupBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is VaultSetup &&
        createdAt == other.createdAt &&
        isFirst == other.isFirst &&
        fileName == other.fileName &&
        cloudLinkSentAt == other.cloudLinkSentAt &&
        seen == other.seen &&
        done == other.done &&
        putOff == other.putOff &&
        putOffAt == other.putOffAt &&
        copySavedAt == other.copySavedAt &&
        paperFirst == other.paperFirst &&
        paperAt == other.paperAt &&
        practised == other.practised &&
        practiseAt == other.practiseAt &&
        practiseOff == other.practiseOff &&
        checkedDays == other.checkedDays;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, createdAt.hashCode);
    _$hash = $jc(_$hash, isFirst.hashCode);
    _$hash = $jc(_$hash, fileName.hashCode);
    _$hash = $jc(_$hash, cloudLinkSentAt.hashCode);
    _$hash = $jc(_$hash, seen.hashCode);
    _$hash = $jc(_$hash, done.hashCode);
    _$hash = $jc(_$hash, putOff.hashCode);
    _$hash = $jc(_$hash, putOffAt.hashCode);
    _$hash = $jc(_$hash, copySavedAt.hashCode);
    _$hash = $jc(_$hash, paperFirst.hashCode);
    _$hash = $jc(_$hash, paperAt.hashCode);
    _$hash = $jc(_$hash, practised.hashCode);
    _$hash = $jc(_$hash, practiseAt.hashCode);
    _$hash = $jc(_$hash, practiseOff.hashCode);
    _$hash = $jc(_$hash, checkedDays.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'VaultSetup')
          ..add('createdAt', createdAt)
          ..add('isFirst', isFirst)
          ..add('fileName', fileName)
          ..add('cloudLinkSentAt', cloudLinkSentAt)
          ..add('seen', seen)
          ..add('done', done)
          ..add('putOff', putOff)
          ..add('putOffAt', putOffAt)
          ..add('copySavedAt', copySavedAt)
          ..add('paperFirst', paperFirst)
          ..add('paperAt', paperAt)
          ..add('practised', practised)
          ..add('practiseAt', practiseAt)
          ..add('practiseOff', practiseOff)
          ..add('checkedDays', checkedDays))
        .toString();
  }
}

class VaultSetupBuilder implements Builder<VaultSetup, VaultSetupBuilder> {
  _$VaultSetup? _$v;

  DateTime? _createdAt;
  DateTime? get createdAt => _$this._createdAt;
  set createdAt(DateTime? createdAt) => _$this._createdAt = createdAt;

  bool? _isFirst;
  bool? get isFirst => _$this._isFirst;
  set isFirst(bool? isFirst) => _$this._isFirst = isFirst;

  String? _fileName;
  String? get fileName => _$this._fileName;
  set fileName(String? fileName) => _$this._fileName = fileName;

  DateTime? _cloudLinkSentAt;
  DateTime? get cloudLinkSentAt => _$this._cloudLinkSentAt;
  set cloudLinkSentAt(DateTime? cloudLinkSentAt) =>
      _$this._cloudLinkSentAt = cloudLinkSentAt;

  SetBuilder<String>? _seen;
  SetBuilder<String> get seen => _$this._seen ??= SetBuilder<String>();
  set seen(SetBuilder<String>? seen) => _$this._seen = seen;

  SetBuilder<String>? _done;
  SetBuilder<String> get done => _$this._done ??= SetBuilder<String>();
  set done(SetBuilder<String>? done) => _$this._done = done;

  SetBuilder<String>? _putOff;
  SetBuilder<String> get putOff => _$this._putOff ??= SetBuilder<String>();
  set putOff(SetBuilder<String>? putOff) => _$this._putOff = putOff;

  DateTime? _putOffAt;
  DateTime? get putOffAt => _$this._putOffAt;
  set putOffAt(DateTime? putOffAt) => _$this._putOffAt = putOffAt;

  DateTime? _copySavedAt;
  DateTime? get copySavedAt => _$this._copySavedAt;
  set copySavedAt(DateTime? copySavedAt) => _$this._copySavedAt = copySavedAt;

  bool? _paperFirst;
  bool? get paperFirst => _$this._paperFirst;
  set paperFirst(bool? paperFirst) => _$this._paperFirst = paperFirst;

  DateTime? _paperAt;
  DateTime? get paperAt => _$this._paperAt;
  set paperAt(DateTime? paperAt) => _$this._paperAt = paperAt;

  int? _practised;
  int? get practised => _$this._practised;
  set practised(int? practised) => _$this._practised = practised;

  DateTime? _practiseAt;
  DateTime? get practiseAt => _$this._practiseAt;
  set practiseAt(DateTime? practiseAt) => _$this._practiseAt = practiseAt;

  bool? _practiseOff;
  bool? get practiseOff => _$this._practiseOff;
  set practiseOff(bool? practiseOff) => _$this._practiseOff = practiseOff;

  int? _checkedDays;
  int? get checkedDays => _$this._checkedDays;
  set checkedDays(int? checkedDays) => _$this._checkedDays = checkedDays;

  VaultSetupBuilder() {
    VaultSetup._setDefaults(this);
  }

  VaultSetupBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _createdAt = $v.createdAt;
      _isFirst = $v.isFirst;
      _fileName = $v.fileName;
      _cloudLinkSentAt = $v.cloudLinkSentAt;
      _seen = $v.seen.toBuilder();
      _done = $v.done.toBuilder();
      _putOff = $v.putOff.toBuilder();
      _putOffAt = $v.putOffAt;
      _copySavedAt = $v.copySavedAt;
      _paperFirst = $v.paperFirst;
      _paperAt = $v.paperAt;
      _practised = $v.practised;
      _practiseAt = $v.practiseAt;
      _practiseOff = $v.practiseOff;
      _checkedDays = $v.checkedDays;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(VaultSetup other) {
    _$v = other as _$VaultSetup;
  }

  @override
  void update(void Function(VaultSetupBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  VaultSetup build() => _build();

  _$VaultSetup _build() {
    _$VaultSetup _$result;
    try {
      _$result =
          _$v ??
          _$VaultSetup._(
            createdAt: BuiltValueNullFieldError.checkNotNull(
              createdAt,
              r'VaultSetup',
              'createdAt',
            ),
            isFirst: BuiltValueNullFieldError.checkNotNull(
              isFirst,
              r'VaultSetup',
              'isFirst',
            ),
            fileName: fileName,
            cloudLinkSentAt: cloudLinkSentAt,
            seen: seen.build(),
            done: done.build(),
            putOff: putOff.build(),
            putOffAt: putOffAt,
            copySavedAt: copySavedAt,
            paperFirst: paperFirst,
            paperAt: paperAt,
            practised: practised,
            practiseAt: practiseAt,
            practiseOff: practiseOff,
            checkedDays: checkedDays,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'seen';
        seen.build();
        _$failedField = 'done';
        done.build();
        _$failedField = 'putOff';
        putOff.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
          r'VaultSetup',
          _$failedField,
          e.toString(),
        );
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

class _$OpenedFile extends OpenedFile {
  @override
  final String uuid;
  @override
  final DateTime? lastOpenedAt;
  @override
  final OpenedFilesSourceType sourceType;
  @override
  final String sourcePath;
  @override
  final String name;
  @override
  final String? biometricStoreName;
  @override
  final String? macOsSecureBookmark;
  @override
  final String? filePickerIdentifier;
  @override
  final int? colorCode;
  @override
  final bool? autofillEnabled;
  @override
  final VaultSetup? setup;

  factory _$OpenedFile([void Function(OpenedFileBuilder)? updates]) =>
      (OpenedFileBuilder()..update(updates))._build();

  _$OpenedFile._({
    required this.uuid,
    this.lastOpenedAt,
    required this.sourceType,
    required this.sourcePath,
    required this.name,
    this.biometricStoreName,
    this.macOsSecureBookmark,
    this.filePickerIdentifier,
    this.colorCode,
    this.autofillEnabled,
    this.setup,
  }) : super._();
  @override
  OpenedFile rebuild(void Function(OpenedFileBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  OpenedFileBuilder toBuilder() => OpenedFileBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is OpenedFile &&
        uuid == other.uuid &&
        sourceType == other.sourceType &&
        sourcePath == other.sourcePath &&
        name == other.name &&
        biometricStoreName == other.biometricStoreName &&
        macOsSecureBookmark == other.macOsSecureBookmark &&
        filePickerIdentifier == other.filePickerIdentifier &&
        colorCode == other.colorCode &&
        autofillEnabled == other.autofillEnabled &&
        setup == other.setup;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, uuid.hashCode);
    _$hash = $jc(_$hash, sourceType.hashCode);
    _$hash = $jc(_$hash, sourcePath.hashCode);
    _$hash = $jc(_$hash, name.hashCode);
    _$hash = $jc(_$hash, biometricStoreName.hashCode);
    _$hash = $jc(_$hash, macOsSecureBookmark.hashCode);
    _$hash = $jc(_$hash, filePickerIdentifier.hashCode);
    _$hash = $jc(_$hash, colorCode.hashCode);
    _$hash = $jc(_$hash, autofillEnabled.hashCode);
    _$hash = $jc(_$hash, setup.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'OpenedFile')
          ..add('uuid', uuid)
          ..add('lastOpenedAt', lastOpenedAt)
          ..add('sourceType', sourceType)
          ..add('sourcePath', sourcePath)
          ..add('name', name)
          ..add('biometricStoreName', biometricStoreName)
          ..add('macOsSecureBookmark', macOsSecureBookmark)
          ..add('filePickerIdentifier', filePickerIdentifier)
          ..add('colorCode', colorCode)
          ..add('autofillEnabled', autofillEnabled)
          ..add('setup', setup))
        .toString();
  }
}

class OpenedFileBuilder implements Builder<OpenedFile, OpenedFileBuilder> {
  _$OpenedFile? _$v;

  String? _uuid;
  String? get uuid => _$this._uuid;
  set uuid(String? uuid) => _$this._uuid = uuid;

  DateTime? _lastOpenedAt;
  DateTime? get lastOpenedAt => _$this._lastOpenedAt;
  set lastOpenedAt(DateTime? lastOpenedAt) =>
      _$this._lastOpenedAt = lastOpenedAt;

  OpenedFilesSourceType? _sourceType;
  OpenedFilesSourceType? get sourceType => _$this._sourceType;
  set sourceType(OpenedFilesSourceType? sourceType) =>
      _$this._sourceType = sourceType;

  String? _sourcePath;
  String? get sourcePath => _$this._sourcePath;
  set sourcePath(String? sourcePath) => _$this._sourcePath = sourcePath;

  String? _name;
  String? get name => _$this._name;
  set name(String? name) => _$this._name = name;

  String? _biometricStoreName;
  String? get biometricStoreName => _$this._biometricStoreName;
  set biometricStoreName(String? biometricStoreName) =>
      _$this._biometricStoreName = biometricStoreName;

  String? _macOsSecureBookmark;
  String? get macOsSecureBookmark => _$this._macOsSecureBookmark;
  set macOsSecureBookmark(String? macOsSecureBookmark) =>
      _$this._macOsSecureBookmark = macOsSecureBookmark;

  String? _filePickerIdentifier;
  String? get filePickerIdentifier => _$this._filePickerIdentifier;
  set filePickerIdentifier(String? filePickerIdentifier) =>
      _$this._filePickerIdentifier = filePickerIdentifier;

  int? _colorCode;
  int? get colorCode => _$this._colorCode;
  set colorCode(int? colorCode) => _$this._colorCode = colorCode;

  bool? _autofillEnabled;
  bool? get autofillEnabled => _$this._autofillEnabled;
  set autofillEnabled(bool? autofillEnabled) =>
      _$this._autofillEnabled = autofillEnabled;

  VaultSetupBuilder? _setup;
  VaultSetupBuilder get setup => _$this._setup ??= VaultSetupBuilder();
  set setup(VaultSetupBuilder? setup) => _$this._setup = setup;

  OpenedFileBuilder();

  OpenedFileBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _uuid = $v.uuid;
      _lastOpenedAt = $v.lastOpenedAt;
      _sourceType = $v.sourceType;
      _sourcePath = $v.sourcePath;
      _name = $v.name;
      _biometricStoreName = $v.biometricStoreName;
      _macOsSecureBookmark = $v.macOsSecureBookmark;
      _filePickerIdentifier = $v.filePickerIdentifier;
      _colorCode = $v.colorCode;
      _autofillEnabled = $v.autofillEnabled;
      _setup = $v.setup?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(OpenedFile other) {
    _$v = other as _$OpenedFile;
  }

  @override
  void update(void Function(OpenedFileBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  OpenedFile build() => _build();

  _$OpenedFile _build() {
    _$OpenedFile _$result;
    try {
      _$result =
          _$v ??
          _$OpenedFile._(
            uuid: BuiltValueNullFieldError.checkNotNull(
              uuid,
              r'OpenedFile',
              'uuid',
            ),
            lastOpenedAt: lastOpenedAt,
            sourceType: BuiltValueNullFieldError.checkNotNull(
              sourceType,
              r'OpenedFile',
              'sourceType',
            ),
            sourcePath: BuiltValueNullFieldError.checkNotNull(
              sourcePath,
              r'OpenedFile',
              'sourcePath',
            ),
            name: BuiltValueNullFieldError.checkNotNull(
              name,
              r'OpenedFile',
              'name',
            ),
            biometricStoreName: biometricStoreName,
            macOsSecureBookmark: macOsSecureBookmark,
            filePickerIdentifier: filePickerIdentifier,
            colorCode: colorCode,
            autofillEnabled: autofillEnabled,
            setup: _setup?.build(),
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'setup';
        _setup?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
          r'OpenedFile',
          _$failedField,
          e.toString(),
        );
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

class _$AppData extends AppData {
  @override
  final BuiltList<OpenedFile> previousFiles;
  @override
  final int? passwordGeneratorLength;
  @override
  final BuiltSet<String> passwordGeneratorCharacterSets;
  @override
  final bool? passwordGeneratorWords;
  @override
  final String? manualUserType;
  @override
  final DateTime? firstLaunchedAt;
  @override
  final AppDataTheme? theme;
  @override
  final BuiltList<String>? dismissedBackupLocalFiles;
  @override
  final bool? dismissedAutofillSuggestion;
  @override
  final bool? dismissedPasskeySuggestion;
  @override
  final bool? dismissedSaveLogins;
  @override
  final DateTime? accountChangeSeenAt;
  @override
  final DateTime? accountDeletionSeenAt;
  @override
  final bool? dismissedOwnMailAddress;
  @override
  final double? themeVisualDensity;
  @override
  final double? themeFontSizeFactor;
  @override
  final bool? diacOptIn;
  @override
  final int? lastBuildId;
  @override
  final bool? secureWindow;
  @override
  final int? idleLockMinutes;
  @override
  final String? localeOverride;
  @override
  final bool? fetchWebsiteIcons;
  @override
  final bool? authPassCloudAttachments;
  @override
  final bool systemWideShortcuts;
  @override
  final String? searchFields;
  @override
  final String? onboardingStep;
  @override
  final BuiltSet<String>? autofillCopiesToRemove;

  factory _$AppData([void Function(AppDataBuilder)? updates]) =>
      (AppDataBuilder()..update(updates))._build();

  _$AppData._({
    required this.previousFiles,
    this.passwordGeneratorLength,
    required this.passwordGeneratorCharacterSets,
    this.passwordGeneratorWords,
    this.manualUserType,
    this.firstLaunchedAt,
    this.theme,
    this.dismissedBackupLocalFiles,
    this.dismissedAutofillSuggestion,
    this.dismissedPasskeySuggestion,
    this.dismissedSaveLogins,
    this.accountChangeSeenAt,
    this.accountDeletionSeenAt,
    this.dismissedOwnMailAddress,
    this.themeVisualDensity,
    this.themeFontSizeFactor,
    this.diacOptIn,
    this.lastBuildId,
    this.secureWindow,
    this.idleLockMinutes,
    this.localeOverride,
    this.fetchWebsiteIcons,
    this.authPassCloudAttachments,
    required this.systemWideShortcuts,
    this.searchFields,
    this.onboardingStep,
    this.autofillCopiesToRemove,
  }) : super._();
  @override
  AppData rebuild(void Function(AppDataBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  AppDataBuilder toBuilder() => AppDataBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is AppData &&
        previousFiles == other.previousFiles &&
        passwordGeneratorLength == other.passwordGeneratorLength &&
        passwordGeneratorCharacterSets ==
            other.passwordGeneratorCharacterSets &&
        passwordGeneratorWords == other.passwordGeneratorWords &&
        manualUserType == other.manualUserType &&
        firstLaunchedAt == other.firstLaunchedAt &&
        theme == other.theme &&
        dismissedBackupLocalFiles == other.dismissedBackupLocalFiles &&
        dismissedAutofillSuggestion == other.dismissedAutofillSuggestion &&
        dismissedPasskeySuggestion == other.dismissedPasskeySuggestion &&
        dismissedSaveLogins == other.dismissedSaveLogins &&
        accountChangeSeenAt == other.accountChangeSeenAt &&
        accountDeletionSeenAt == other.accountDeletionSeenAt &&
        dismissedOwnMailAddress == other.dismissedOwnMailAddress &&
        themeVisualDensity == other.themeVisualDensity &&
        themeFontSizeFactor == other.themeFontSizeFactor &&
        diacOptIn == other.diacOptIn &&
        lastBuildId == other.lastBuildId &&
        secureWindow == other.secureWindow &&
        idleLockMinutes == other.idleLockMinutes &&
        localeOverride == other.localeOverride &&
        fetchWebsiteIcons == other.fetchWebsiteIcons &&
        authPassCloudAttachments == other.authPassCloudAttachments &&
        systemWideShortcuts == other.systemWideShortcuts &&
        searchFields == other.searchFields &&
        onboardingStep == other.onboardingStep &&
        autofillCopiesToRemove == other.autofillCopiesToRemove;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, previousFiles.hashCode);
    _$hash = $jc(_$hash, passwordGeneratorLength.hashCode);
    _$hash = $jc(_$hash, passwordGeneratorCharacterSets.hashCode);
    _$hash = $jc(_$hash, passwordGeneratorWords.hashCode);
    _$hash = $jc(_$hash, manualUserType.hashCode);
    _$hash = $jc(_$hash, firstLaunchedAt.hashCode);
    _$hash = $jc(_$hash, theme.hashCode);
    _$hash = $jc(_$hash, dismissedBackupLocalFiles.hashCode);
    _$hash = $jc(_$hash, dismissedAutofillSuggestion.hashCode);
    _$hash = $jc(_$hash, dismissedPasskeySuggestion.hashCode);
    _$hash = $jc(_$hash, dismissedSaveLogins.hashCode);
    _$hash = $jc(_$hash, accountChangeSeenAt.hashCode);
    _$hash = $jc(_$hash, accountDeletionSeenAt.hashCode);
    _$hash = $jc(_$hash, dismissedOwnMailAddress.hashCode);
    _$hash = $jc(_$hash, themeVisualDensity.hashCode);
    _$hash = $jc(_$hash, themeFontSizeFactor.hashCode);
    _$hash = $jc(_$hash, diacOptIn.hashCode);
    _$hash = $jc(_$hash, lastBuildId.hashCode);
    _$hash = $jc(_$hash, secureWindow.hashCode);
    _$hash = $jc(_$hash, idleLockMinutes.hashCode);
    _$hash = $jc(_$hash, localeOverride.hashCode);
    _$hash = $jc(_$hash, fetchWebsiteIcons.hashCode);
    _$hash = $jc(_$hash, authPassCloudAttachments.hashCode);
    _$hash = $jc(_$hash, systemWideShortcuts.hashCode);
    _$hash = $jc(_$hash, searchFields.hashCode);
    _$hash = $jc(_$hash, onboardingStep.hashCode);
    _$hash = $jc(_$hash, autofillCopiesToRemove.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'AppData')
          ..add('previousFiles', previousFiles)
          ..add('passwordGeneratorLength', passwordGeneratorLength)
          ..add(
            'passwordGeneratorCharacterSets',
            passwordGeneratorCharacterSets,
          )
          ..add('passwordGeneratorWords', passwordGeneratorWords)
          ..add('manualUserType', manualUserType)
          ..add('firstLaunchedAt', firstLaunchedAt)
          ..add('theme', theme)
          ..add('dismissedBackupLocalFiles', dismissedBackupLocalFiles)
          ..add('dismissedAutofillSuggestion', dismissedAutofillSuggestion)
          ..add('dismissedPasskeySuggestion', dismissedPasskeySuggestion)
          ..add('dismissedSaveLogins', dismissedSaveLogins)
          ..add('accountChangeSeenAt', accountChangeSeenAt)
          ..add('accountDeletionSeenAt', accountDeletionSeenAt)
          ..add('dismissedOwnMailAddress', dismissedOwnMailAddress)
          ..add('themeVisualDensity', themeVisualDensity)
          ..add('themeFontSizeFactor', themeFontSizeFactor)
          ..add('diacOptIn', diacOptIn)
          ..add('lastBuildId', lastBuildId)
          ..add('secureWindow', secureWindow)
          ..add('idleLockMinutes', idleLockMinutes)
          ..add('localeOverride', localeOverride)
          ..add('fetchWebsiteIcons', fetchWebsiteIcons)
          ..add('authPassCloudAttachments', authPassCloudAttachments)
          ..add('systemWideShortcuts', systemWideShortcuts)
          ..add('searchFields', searchFields)
          ..add('onboardingStep', onboardingStep)
          ..add('autofillCopiesToRemove', autofillCopiesToRemove))
        .toString();
  }
}

class AppDataBuilder implements Builder<AppData, AppDataBuilder> {
  _$AppData? _$v;

  ListBuilder<OpenedFile>? _previousFiles;
  ListBuilder<OpenedFile> get previousFiles =>
      _$this._previousFiles ??= ListBuilder<OpenedFile>();
  set previousFiles(ListBuilder<OpenedFile>? previousFiles) =>
      _$this._previousFiles = previousFiles;

  int? _passwordGeneratorLength;
  int? get passwordGeneratorLength => _$this._passwordGeneratorLength;
  set passwordGeneratorLength(int? passwordGeneratorLength) =>
      _$this._passwordGeneratorLength = passwordGeneratorLength;

  SetBuilder<String>? _passwordGeneratorCharacterSets;
  SetBuilder<String> get passwordGeneratorCharacterSets =>
      _$this._passwordGeneratorCharacterSets ??= SetBuilder<String>();
  set passwordGeneratorCharacterSets(
    SetBuilder<String>? passwordGeneratorCharacterSets,
  ) => _$this._passwordGeneratorCharacterSets = passwordGeneratorCharacterSets;

  bool? _passwordGeneratorWords;
  bool? get passwordGeneratorWords => _$this._passwordGeneratorWords;
  set passwordGeneratorWords(bool? passwordGeneratorWords) =>
      _$this._passwordGeneratorWords = passwordGeneratorWords;

  String? _manualUserType;
  String? get manualUserType => _$this._manualUserType;
  set manualUserType(String? manualUserType) =>
      _$this._manualUserType = manualUserType;

  DateTime? _firstLaunchedAt;
  DateTime? get firstLaunchedAt => _$this._firstLaunchedAt;
  set firstLaunchedAt(DateTime? firstLaunchedAt) =>
      _$this._firstLaunchedAt = firstLaunchedAt;

  AppDataTheme? _theme;
  AppDataTheme? get theme => _$this._theme;
  set theme(AppDataTheme? theme) => _$this._theme = theme;

  ListBuilder<String>? _dismissedBackupLocalFiles;
  ListBuilder<String> get dismissedBackupLocalFiles =>
      _$this._dismissedBackupLocalFiles ??= ListBuilder<String>();
  set dismissedBackupLocalFiles(
    ListBuilder<String>? dismissedBackupLocalFiles,
  ) => _$this._dismissedBackupLocalFiles = dismissedBackupLocalFiles;

  bool? _dismissedAutofillSuggestion;
  bool? get dismissedAutofillSuggestion => _$this._dismissedAutofillSuggestion;
  set dismissedAutofillSuggestion(bool? dismissedAutofillSuggestion) =>
      _$this._dismissedAutofillSuggestion = dismissedAutofillSuggestion;

  bool? _dismissedPasskeySuggestion;
  bool? get dismissedPasskeySuggestion => _$this._dismissedPasskeySuggestion;
  set dismissedPasskeySuggestion(bool? dismissedPasskeySuggestion) =>
      _$this._dismissedPasskeySuggestion = dismissedPasskeySuggestion;

  bool? _dismissedSaveLogins;
  bool? get dismissedSaveLogins => _$this._dismissedSaveLogins;
  set dismissedSaveLogins(bool? dismissedSaveLogins) =>
      _$this._dismissedSaveLogins = dismissedSaveLogins;

  DateTime? _accountChangeSeenAt;
  DateTime? get accountChangeSeenAt => _$this._accountChangeSeenAt;
  set accountChangeSeenAt(DateTime? accountChangeSeenAt) =>
      _$this._accountChangeSeenAt = accountChangeSeenAt;

  DateTime? _accountDeletionSeenAt;
  DateTime? get accountDeletionSeenAt => _$this._accountDeletionSeenAt;
  set accountDeletionSeenAt(DateTime? accountDeletionSeenAt) =>
      _$this._accountDeletionSeenAt = accountDeletionSeenAt;

  bool? _dismissedOwnMailAddress;
  bool? get dismissedOwnMailAddress => _$this._dismissedOwnMailAddress;
  set dismissedOwnMailAddress(bool? dismissedOwnMailAddress) =>
      _$this._dismissedOwnMailAddress = dismissedOwnMailAddress;

  double? _themeVisualDensity;
  double? get themeVisualDensity => _$this._themeVisualDensity;
  set themeVisualDensity(double? themeVisualDensity) =>
      _$this._themeVisualDensity = themeVisualDensity;

  double? _themeFontSizeFactor;
  double? get themeFontSizeFactor => _$this._themeFontSizeFactor;
  set themeFontSizeFactor(double? themeFontSizeFactor) =>
      _$this._themeFontSizeFactor = themeFontSizeFactor;

  bool? _diacOptIn;
  bool? get diacOptIn => _$this._diacOptIn;
  set diacOptIn(bool? diacOptIn) => _$this._diacOptIn = diacOptIn;

  int? _lastBuildId;
  int? get lastBuildId => _$this._lastBuildId;
  set lastBuildId(int? lastBuildId) => _$this._lastBuildId = lastBuildId;

  bool? _secureWindow;
  bool? get secureWindow => _$this._secureWindow;
  set secureWindow(bool? secureWindow) => _$this._secureWindow = secureWindow;

  int? _idleLockMinutes;
  int? get idleLockMinutes => _$this._idleLockMinutes;
  set idleLockMinutes(int? idleLockMinutes) =>
      _$this._idleLockMinutes = idleLockMinutes;

  String? _localeOverride;
  String? get localeOverride => _$this._localeOverride;
  set localeOverride(String? localeOverride) =>
      _$this._localeOverride = localeOverride;

  bool? _fetchWebsiteIcons;
  bool? get fetchWebsiteIcons => _$this._fetchWebsiteIcons;
  set fetchWebsiteIcons(bool? fetchWebsiteIcons) =>
      _$this._fetchWebsiteIcons = fetchWebsiteIcons;

  bool? _authPassCloudAttachments;
  bool? get authPassCloudAttachments => _$this._authPassCloudAttachments;
  set authPassCloudAttachments(bool? authPassCloudAttachments) =>
      _$this._authPassCloudAttachments = authPassCloudAttachments;

  bool? _systemWideShortcuts;
  bool? get systemWideShortcuts => _$this._systemWideShortcuts;
  set systemWideShortcuts(bool? systemWideShortcuts) =>
      _$this._systemWideShortcuts = systemWideShortcuts;

  String? _searchFields;
  String? get searchFields => _$this._searchFields;
  set searchFields(String? searchFields) => _$this._searchFields = searchFields;

  String? _onboardingStep;
  String? get onboardingStep => _$this._onboardingStep;
  set onboardingStep(String? onboardingStep) =>
      _$this._onboardingStep = onboardingStep;

  SetBuilder<String>? _autofillCopiesToRemove;
  SetBuilder<String> get autofillCopiesToRemove =>
      _$this._autofillCopiesToRemove ??= SetBuilder<String>();
  set autofillCopiesToRemove(SetBuilder<String>? autofillCopiesToRemove) =>
      _$this._autofillCopiesToRemove = autofillCopiesToRemove;

  AppDataBuilder() {
    AppData._setDefaults(this);
  }

  AppDataBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _previousFiles = $v.previousFiles.toBuilder();
      _passwordGeneratorLength = $v.passwordGeneratorLength;
      _passwordGeneratorCharacterSets = $v.passwordGeneratorCharacterSets
          .toBuilder();
      _passwordGeneratorWords = $v.passwordGeneratorWords;
      _manualUserType = $v.manualUserType;
      _firstLaunchedAt = $v.firstLaunchedAt;
      _theme = $v.theme;
      _dismissedBackupLocalFiles = $v.dismissedBackupLocalFiles?.toBuilder();
      _dismissedAutofillSuggestion = $v.dismissedAutofillSuggestion;
      _dismissedPasskeySuggestion = $v.dismissedPasskeySuggestion;
      _dismissedSaveLogins = $v.dismissedSaveLogins;
      _accountChangeSeenAt = $v.accountChangeSeenAt;
      _accountDeletionSeenAt = $v.accountDeletionSeenAt;
      _dismissedOwnMailAddress = $v.dismissedOwnMailAddress;
      _themeVisualDensity = $v.themeVisualDensity;
      _themeFontSizeFactor = $v.themeFontSizeFactor;
      _diacOptIn = $v.diacOptIn;
      _lastBuildId = $v.lastBuildId;
      _secureWindow = $v.secureWindow;
      _idleLockMinutes = $v.idleLockMinutes;
      _localeOverride = $v.localeOverride;
      _fetchWebsiteIcons = $v.fetchWebsiteIcons;
      _authPassCloudAttachments = $v.authPassCloudAttachments;
      _systemWideShortcuts = $v.systemWideShortcuts;
      _searchFields = $v.searchFields;
      _onboardingStep = $v.onboardingStep;
      _autofillCopiesToRemove = $v.autofillCopiesToRemove?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(AppData other) {
    _$v = other as _$AppData;
  }

  @override
  void update(void Function(AppDataBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  AppData build() => _build();

  _$AppData _build() {
    _$AppData _$result;
    try {
      _$result =
          _$v ??
          _$AppData._(
            previousFiles: previousFiles.build(),
            passwordGeneratorLength: passwordGeneratorLength,
            passwordGeneratorCharacterSets: passwordGeneratorCharacterSets
                .build(),
            passwordGeneratorWords: passwordGeneratorWords,
            manualUserType: manualUserType,
            firstLaunchedAt: firstLaunchedAt,
            theme: theme,
            dismissedBackupLocalFiles: _dismissedBackupLocalFiles?.build(),
            dismissedAutofillSuggestion: dismissedAutofillSuggestion,
            dismissedPasskeySuggestion: dismissedPasskeySuggestion,
            dismissedSaveLogins: dismissedSaveLogins,
            accountChangeSeenAt: accountChangeSeenAt,
            accountDeletionSeenAt: accountDeletionSeenAt,
            dismissedOwnMailAddress: dismissedOwnMailAddress,
            themeVisualDensity: themeVisualDensity,
            themeFontSizeFactor: themeFontSizeFactor,
            diacOptIn: diacOptIn,
            lastBuildId: lastBuildId,
            secureWindow: secureWindow,
            idleLockMinutes: idleLockMinutes,
            localeOverride: localeOverride,
            fetchWebsiteIcons: fetchWebsiteIcons,
            authPassCloudAttachments: authPassCloudAttachments,
            systemWideShortcuts: BuiltValueNullFieldError.checkNotNull(
              systemWideShortcuts,
              r'AppData',
              'systemWideShortcuts',
            ),
            searchFields: searchFields,
            onboardingStep: onboardingStep,
            autofillCopiesToRemove: _autofillCopiesToRemove?.build(),
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'previousFiles';
        previousFiles.build();

        _$failedField = 'passwordGeneratorCharacterSets';
        passwordGeneratorCharacterSets.build();

        _$failedField = 'dismissedBackupLocalFiles';
        _dismissedBackupLocalFiles?.build();

        _$failedField = 'autofillCopiesToRemove';
        _autofillCopiesToRemove?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
          r'AppData',
          _$failedField,
          e.toString(),
        );
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
