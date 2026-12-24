import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/utils/constants.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:xml/xml.dart';

final _logger = Logger('kdbx4_upgrade');

/// Why a database was not upgraded to KDBX 4.
enum Kdbx4UpgradeFailure {
  /// The place the file was opened from cannot be written to.
  readOnly,

  /// There are changes which are not saved, or an open form.
  unsavedChanges,

  /// Entries share an id. They have to be repaired first.
  duplicateEntries,

  /// The current file could not be loaded from where it is stored.
  unavailable,

  /// Somebody, possibly another device, upgraded the file already.
  alreadyUpgraded,

  /// The database changed, here or in storage, since the upgrade was prepared.
  changed,

  /// The upgraded file could not be read, or differs from the original.
  checkFailed,

  /// The upgraded file could not be written.
  notSaved,
}

/// The database was not upgraded, and the open database is as it was before.
///
/// Carries no details of the original error. Errors of a parser can quote the
/// decrypted file.
class Kdbx4UpgradeException implements Exception {
  const Kdbx4UpgradeException(this.failure);

  final Kdbx4UpgradeFailure failure;

  @NonNls
  @override
  String toString() => 'Kdbx4UpgradeException{$failure}';
}

/// A database which is ready to be upgraded.
class Kdbx4UpgradePlan {
  Kdbx4UpgradePlan({required this.file, required this.original});

  final KdbxFile file;

  /// The file as it is stored right now.
  final FileContent original;

  /// What a copy of the file has to contain.
  Uint8List get originalBytes => original.content;
}

/// An upgraded file which was compared with its original.
typedef Kdbx4Conversion = ({Uint8List bytes, int entryCount});

/// Converts [original] to KDBX 4 without touching any open database.
///
/// The result is read again with the same [credentials] and has to contain the
/// same data. Throws a [Kdbx4UpgradeException] otherwise.
Future<Kdbx4Conversion> convertToKdbx4(
  KdbxFormat format,
  Uint8List original,
  Credentials credentials,
) async {
  try {
    // Only the digests are kept of the original, so there is never more than
    // one additional copy of the decrypted database in memory.
    final (bytes, expected) = await _upgrade(format, original, credentials);
    final upgraded = await format.read(bytes, credentials);
    try {
      final actual = KdbxContentDigest.of(upgraded);
      final differences = expected.differences(actual);
      if (upgraded.header.version < KdbxVersion.V4 || differences.isNotEmpty) {
        _logger.severe('Upgraded file differs from the original: $differences');
        throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.checkFailed);
      }
      return (
        bytes: bytes,
        entryCount: upgraded.body.rootGroup.getAllEntries().length,
      );
    } finally {
      upgraded.dispose();
    }
  } on Kdbx4UpgradeException {
    rethrow;
  } catch (error, stackTrace) {
    // The message can contain a part of the decrypted file.
    _logger.severe(
      'Unable to check the upgraded file. ${error.runtimeType}',
      null,
      stackTrace,
    );
    throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.checkFailed);
  }
}

Future<(Uint8List, KdbxContentDigest)> _upgrade(
  KdbxFormat format,
  Uint8List original,
  Credentials credentials,
) async {
  final file = await format.read(original, credentials);
  try {
    final digest = KdbxContentDigest.of(file);
    file.upgrade(KdbxVersion.V4.major);
    return (await file.save(), digest);
  } finally {
    file.dispose();
  }
}

/// Makes the next save of [file] write KDBX 4, after its upgraded file was
/// stored. This is no change of the database, so it does not mark anything as
/// unsaved.
@NonNls
void continueAsKdbx4(KdbxFile file) {
  file.header.upgrade(KdbxVersion.V4.major);
  // Only KDBX 3 has it, and it would not fit the new header.
  file.body.meta.node.children.removeWhere(
    (child) => child is XmlElement && child.name.local == 'HeaderHash',
  );
}

/// What a KDBX 4 header says about how to encrypt the file. Everything else in
/// there is created again by each save.
@NonNls
const _encryptionSettings = {
  'CipherID',
  'CompressionFlags',
  'KdfParameters',
  'PublicCustomData',
};

/// Merges [stored] into the open [file], like [KdbxFile.merge].
///
/// If another device upgraded the stored file, the next save of [file] writes
/// KDBX 4 as well, with the encryption settings chosen there. [file] must not
/// be in the middle of a save.
MergeContext mergeStoredFile(KdbxFile file, KdbxFile stored) {
  // Leaves the file unchanged if it fails.
  final result = file.merge(stored);
  if (file.header.version < KdbxVersion.V4 &&
      stored.header.version >= KdbxVersion.V4) {
    continueAsKdbx4(file);
    file.header.fields.addEntries(
      stored.header.fields.entries.where(
        (field) => _encryptionSettings.contains(field.key.name),
      ),
    );
  }
  return result;
}

/// Settings which have no date of their own, and which a merge does not take
/// over. View state is not worth a merge.
@NonNls
const _undatedSettings = [
  'HistoryMaxItems',
  'HistoryMaxSize',
  'MaintenanceHistoryDays',
  'MasterKeyChangeRec',
  'MasterKeyChangeForce',
  'Color',
];

/// Whether [file] has a change which [stored] neither has nor replaced.
///
/// This happens if another device wrote an older copy of the database. It
/// merges into [stored], which must not be used for anything else afterwards.
bool hasChangesMissingIn(KdbxFile stored, KdbxFile file) {
  final ours = file.body.meta;
  final theirs = stored.body.meta;
  String setting(KdbxMeta meta, String name) =>
      meta.node.getElement(name)?.innerText ?? nonNls('');

  // A merge does not report changed settings. Without a date nobody can tell
  // which one is newer, so any difference counts.
  return _undatedSettings.any((name) {
        final value = setting(ours, name);
        return value.isNotEmpty && value != setting(theirs, name);
      }) ||
      ours.customData.entries.any(
        (item) => !theirs.customData.containsKey(item.key),
      ) ||
      ours.customIcons.keys.any(
        (uuid) => !theirs.customIcons.containsKey(uuid),
      ) ||
      ours.entryTemplatesGroupChanged.isAfter(
        theirs.entryTemplatesGroupChanged,
      ) ||
      ours.databaseNameChanged.isAfter(theirs.databaseNameChanged) ||
      ours.databaseDescriptionChanged.isAfter(
        theirs.databaseDescriptionChanged,
      ) ||
      ours.defaultUserNameChanged.isAfter(theirs.defaultUserNameChanged) ||
      ours.recycleBinChanged.isAfter(theirs.recycleBinChanged) ||
      ours.settingsChanged.isAfter(theirs.settingsChanged) ||
      stored.merge(file).totalChanges() > 0;
}

/// Digests of everything a database file contains, to compare two files which
/// use a different version of the format.
///
/// This reads the XML of a file which was just parsed and not the objects of
/// the kdbx package. So it also notices data which that package does not know
/// and drops.
///
/// These differences are not reported, because the format requires them or they
/// have no meaning:
///
///  * dates are text in KDBX 3 and can be binary in KDBX 4, in full seconds,
///  * AuthPass used to write `true` where KeePass and newer versions of the kdbx
///    package write `True`,
///  * KDBX 3 keeps attachments in the settings, KDBX 4 in the header. Their
///    ids can change, and those which no entry uses are removed,
///  * the header hash only exists in KDBX 3, and an upgrade updates the time
///    the settings were changed,
///  * an empty element is the same as a missing one,
///  * elements with different names can change their order.
class KdbxContentDigest {
  KdbxContentDigest._(this._parts);

  factory KdbxContentDigest.of(KdbxFile file) {
    final builder = _DigestBuilder(file);
    builder.addPart(file.body.node);
    return KdbxContentDigest._(builder.parts);
  }

  final List<({String name, String digest})> _parts;

  /// The kind of the parts which differ. Never contains any data.
  @NonNls
  Set<String> differences(KdbxContentDigest other) => {
    if (_parts.length != other._parts.length) ...{
      'number of groups and entries',
    },
    for (final (index, part) in _parts.indexed) ...{
      if (index >= other._parts.length || other._parts[index] != part) ...{
        part.name,
      },
    },
  };

  @visibleForTesting
  int get length => _parts.length;
}

class _DigestBuilder {
  _DigestBuilder(this.file);

  @NonNls
  static const _separateParts = {'Meta', 'Group', 'Entry'};
  @NonNls
  static const _ignoredSettings = {'Binaries', 'HeaderHash', 'SettingsChanged'};

  /// These only have a meaning if there is something in them. Some programs
  /// write a line break into the empty ones.
  @NonNls
  static const _lists = {
    'CustomData',
    'CustomIcons',
    'DeletedObjects',
    'History',
  };

  /// Yes or no values the kdbx package can spell differently when it saves,
  /// with the element they are in.
  @NonNls
  static const _booleanParents = {
    'Expires': 'Times',
    'RecycleBinEnabled': 'Meta',
    'IsExpanded': 'Group',
    'EnableAutoType': 'Group',
    'EnableSearching': 'Group',
  };
  @NonNls
  static final _dateName = RegExp(r'(Time|Changed)$');

  /// Seconds from the year 1, where KDBX 4 starts, to 1970.
  static const _epochSeconds = 62135596800;

  final KdbxFile file;
  final parts = <({String name, String digest})>[];
  final _attachments = Map<KdbxBinary, String>.identity();

  /// Adds a digest of [element], and one for each part inside of it.
  void addPart(XmlElement element) {
    // Reserve the place, so that a part is always listed before its children.
    final index = parts.length;
    parts.add((name: element.name.local, digest: CharConstants.empty));
    final children = <XmlElement>[];
    final content = _describe(element, children);
    parts[index] = (
      name: element.name.local,
      digest: _hash(utf8.encode(json.encode(content))),
    );
    // KeePass writes entries before groups, the kdbx package the other way.
    for (final kind in _separateParts) {
      children.where((child) => child.name.local == kind).forEach(addPart);
    }
  }

  /// Returns null for an element without any content.
  ///
  /// The result is encoded as JSON, so two different contents can never look
  /// the same.
  @NonNls
  Object? _describe(XmlElement element, List<XmlElement> separate) {
    final name = element.name.local;
    final parent = element.parentElement?.name.local;
    if (name == 'Value' && parent == 'Binary') {
      return _describeAttachment(element);
    }
    if (name == 'Value') {
      final protected = KdbxFile.protectedValueForNode(element);
      if (protected != null) {
        return ['protected', protected.getText()];
      }
    }

    final attributes = {
      for (final attribute in element.attributes) ...{
        if (!_isDefault(attribute)) ...{
          attribute.name.local: attribute.value,
        },
      },
    };
    final children = <String, List<Object?>>{};
    for (final child in element.childElements) {
      final childName = child.name.local;
      if (name == 'Meta' && _ignoredSettings.contains(childName)) {
        continue;
      }
      final Object? content;
      // Old versions of an entry belong to the digest of the entry.
      if (_separateParts.contains(childName) && name != 'History') {
        separate.add(child);
        content = child.getElement('UUID')?.innerText ?? childName;
      } else {
        content = _describe(child, separate);
      }
      if (content != null) {
        (children[childName] ??= []).add(content);
      }
    }
    final text = element.childElements.isEmpty && !_lists.contains(name)
        ? element.innerText
        : CharConstants.empty;
    if (text.isEmpty && attributes.isEmpty && children.isEmpty) {
      return null;
    }
    return [
      if (text.isNotEmpty && _dateName.hasMatch(name)) ...[
        _seconds(text) ?? text,
      ] else if (parent != null && _booleanParents[name] == parent) ...[
        text.toLowerCase(),
      ] else ...[
        text,
      ],
      _sorted(attributes),
      _sorted(children),
    ];
  }

  /// An empty protected field is read as an empty field.
  @NonNls
  static bool _isDefault(XmlAttribute attribute) =>
      attribute.value.toLowerCase() == 'false' ||
      attribute.name.local == 'Protected' &&
          (attribute.parentElement?.innerText.isEmpty ?? true);

  static List<Object?> _sorted(Map<String, Object?> map) => [
    for (final key in map.keys.toList()..sort()) ...[
      [key, map[key]],
    ],
  ];

  @NonNls
  Object _describeAttachment(XmlElement value) {
    final ref = value.getAttribute('Ref');
    final binary = ref == null
        ? KdbxBinary.readBinaryXml(value, isInline: true)
        : file.ctx.binaryById(int.parse(ref));
    if (binary == null) {
      throw const FormatException('Missing attachment');
    }
    return [
      binary.isProtected,
      _attachments[binary] ??= _hash(binary.value),
    ];
  }

  static int? _seconds(String value) {
    if (value.contains(CharConstants.colon)) {
      final date = DateTime.tryParse(value);
      return date == null
          ? null
          : date.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;
    }
    final Uint8List bytes;
    try {
      bytes = base64.decode(value);
    } on FormatException {
      return null;
    }
    if (bytes.length != 8) {
      return null;
    }
    // There is no 64 bit integer on the web.
    var seconds = 0;
    for (final byte in bytes.reversed) {
      seconds = seconds * 256 + byte;
    }
    return seconds - _epochSeconds;
  }

  static String _hash(Uint8List bytes) =>
      base64.encode(SHA256Digest().process(bytes));
}
