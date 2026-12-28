import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/utils/constants.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:xml/xml.dart';

/// AuthPass counts how often it saved a file in the custom data of the file.
/// So this differs after every save.
@NonNls
const saveCountKey = 'codeux.design.authpass.save';

/// With the id of an attachment in AuthPass Cloud, the custom data of a vault
/// has its name and entry. It stays after the attachment was removed.
@NonNls
const cloudAttachmentKeyPrefix = 'codeux.design.authpass.attachment.';

/// With the id of a group or entry, the custom data of a vault has its earlier
/// moves, see `EarlierMoves`.
@NonNls
const earlierMovesKeyPrefix = 'codeux.design.authpass.moves.';

enum DifferenceKind { added, changed, deleted, moved }

/// What a [ValueDifference] is about.
enum ComparedValue {
  /// A field of an entry, see [ValueDifference.name].
  field,

  /// See [ValueDifference.name].
  attachment,

  /// The name of a group or database.
  name,
  notes,
  tags,
  icon,
  expiry,
  defaultUserName,

  /// Only older versions of an entry differ.
  history,

  /// Anything else, like the colors of an entry or the settings for auto-type.
  other,
}

/// One value which is not the same in both files.
class ValueDifference {
  const ValueDifference(this.value, {this.name, this.before, this.after});

  final ComparedValue value;

  /// The key of the field, or the name of the attachment.
  final String? name;

  /// Null if it did not exist. Both are null if there is nothing to show, for
  /// example for an icon.
  final StringValue? before;
  final StringValue? after;

  /// Neither the name nor the value must end up in a log.
  @NonNls
  @override
  String toString() => 'ValueDifference{${value.name}}';
}

/// An entry or group which is not the same in both files.
class ObjectDifference {
  const ObjectDifference({
    required this.kind,
    required this.object,
    required this.label,
    this.values = const [],
    this.movedTo,
    this.time,
  });

  final DifferenceKind kind;

  /// From the newer file, or the older one if only that has it.
  final KdbxObject object;

  /// The name at the time of the comparison.
  final String? label;

  /// For something [DifferenceKind.added] or [DifferenceKind.deleted], all of
  /// its values.
  final List<ValueDifference> values;

  /// The name of the group it is in now. Something [DifferenceKind.changed]
  /// can have been moved as well.
  final String? movedTo;

  /// When it was changed, as far as that is known.
  final DateTime? time;

  bool get isGroup => object is KdbxGroup;

  @NonNls
  @override
  String toString() => 'ObjectDifference{${kind.name}, $values}';
}

/// What has to be done to one KDBX file to get another one.
///
/// This only looks at the content of both files, not at which of them is newer
/// or what a merge would do. Entries and groups are the same if they have the
/// same uuid. It changes neither file.
///
/// Has the content of the entries, so it must be dropped when the files are
/// locked.
class KdbxComparison {
  const KdbxComparison({this.objects = const [], this.settings = const []});

  factory KdbxComparison.of(KdbxFile before, KdbxFile after) =>
      _Comparer(before, after).compare();

  final List<ObjectDifference> objects;

  /// The settings of the database, for example its name.
  final List<ValueDifference> settings;

  int get length => objects.length + settings.length;

  bool get isEmpty => length == 0;

  @NonNls
  @override
  String toString() => 'KdbxComparison{$objects, $settings}';
}

/// When something in the [file] was last changed.
DateTime? lastChangeIn(KdbxFile file) => [
  for (final object in file.body.rootGroup.getAllGroupsAndEntries()) ...[
    object.times.lastModificationTime.get(),
    object.times.locationChanged.get(),
  ],
  ...file.ctx.deletionTimes.values,
  file.body.meta.settingsChanged.get(),
  file.body.meta.databaseNameChanged.get(),
].nonNulls.maxOrNull;

/// The recycle bin of the [file], if it has one.
///
/// Finds it in a damaged file too: [KdbxFile.recycleBin] is null once a group
/// before it has no uuid.
KdbxGroup? recycleBinIn(KdbxFile file) {
  final uuid = file.body.meta.recycleBinUUID.get();
  return uuid == null || uuid.isNil
      ? null
      : file.body.rootGroup.getAllGroups().firstWhereOrNull(
          (group) => group.uuidOrNull == uuid,
        );
}

class _Comparer {
  _Comparer(this.before, this.after);

  /// What is compared on its own, does not matter, or is only about how the
  /// file is displayed. The rest is [ComparedValue.other].
  @NonNls
  static const _handled = {
    'UUID',
    'Times',
    'IconID',
    'CustomIconUUID',
    'PreviousParentGroup',
    'Name',
    'Notes',
    'Tags',
    'String',
    'Binary',
    'History',
    'CustomData',
    'Group',
    'Entry',
    'IsExpanded',
    'LastTopVisibleEntry',
  };

  final KdbxFile before;
  final KdbxFile after;
  late final _binBefore = recycleBinIn(before);
  late final _binAfter = recycleBinIn(after);

  KdbxComparison compare() {
    final old = _objectsOf(before);
    final current = _objectsOf(after);
    final deletionTimes = after.ctx.deletionTimes;
    return KdbxComparison(
      objects: [
        ?_compareRootGroups(),
        for (final MapEntry(key: uuid, value: object) in current.entries) ...[
          ?_compareObject(old[uuid], object),
        ],
        for (final MapEntry(key: uuid, value: object) in old.entries) ...[
          // What was in the recycle bin was deleted before.
          if (!current.containsKey(uuid) &&
              !_isIn(_binBefore, object) &&
              object != _binBefore) ...[
            _deleted(object, time: deletionTimes[uuid]),
          ],
        ],
      ],
      settings: _compareSettings(),
    );
  }

  static bool _isIn(KdbxGroup? bin, KdbxObject object) =>
      bin != null && object.isInGroup(bin);

  /// If a uuid exists more than once, which is an error, the first one counts.
  static Map<KdbxUuid, KdbxObject> _objectsOf(KdbxFile file) {
    final objects = <KdbxUuid, KdbxObject>{};
    for (final object in file.body.rootGroup.getAllGroupsAndEntries()) {
      final uuid = object.uuidOrNull;
      // For the root group, see [_compareRootGroups].
      if (uuid != null && object.parent != null) {
        objects.putIfAbsent(uuid, () => object);
      }
    }
    return objects;
  }

  /// They belong together, even if two unrelated files have other uuids.
  ObjectDifference? _compareRootGroups() {
    final root = after.body.rootGroup;
    final values = _valuesOf(before.body.rootGroup, root);
    return values.isEmpty
        ? null
        : ObjectDifference(
            kind: DifferenceKind.changed,
            object: root,
            label: _labelOf(root),
            values: values,
            time: root.times.lastModificationTime.get(),
          );
  }

  ObjectDifference? _compareObject(KdbxObject? old, KdbxObject object) {
    if (object == _binAfter) {
      // Created together with the first deletion.
      return null;
    }
    final isDeleted = _isIn(_binAfter, object);
    if (old == null) {
      // Created and deleted again.
      return isDeleted
          ? null
          : ObjectDifference(
              kind: DifferenceKind.added,
              object: object,
              label: _labelOf(object),
              values: _valuesOf(null, object),
              time: object.times.lastModificationTime.get(),
            );
    }
    final wasDeleted = _isIn(_binBefore, old);
    if (isDeleted && !wasDeleted) {
      return _deleted(object, time: object.times.locationChanged.get());
    }
    final values = _valuesOf(old, object);
    final moved = !isDeleted && (wasDeleted || !_isSameParent(old, object));
    if (values.isEmpty && !moved) {
      return null;
    }
    return ObjectDifference(
      kind: values.isEmpty ? DifferenceKind.moved : DifferenceKind.changed,
      object: object,
      label: _labelOf(object),
      values: values,
      movedTo: moved ? _labelOf(object.parent!) : null,
      time:
          (values.isEmpty
                  ? object.times.locationChanged
                  : object.times.lastModificationTime)
              .get(),
    );
  }

  static ObjectDifference _deleted(KdbxObject object, {DateTime? time}) =>
      ObjectDifference(
        kind: DifferenceKind.deleted,
        object: object,
        label: _labelOf(object),
        values: _valuesOf(object, null),
        time: time,
      );

  /// Two unrelated files have different root groups.
  static bool _isSameParent(KdbxObject a, KdbxObject b) {
    final first = a.parent!;
    final second = b.parent!;
    return first.uuidOrNull == second.uuidOrNull ||
        (first.parent == null && second.parent == null);
  }

  static String? _labelOf(KdbxObject object) => switch (object) {
    KdbxEntry() => object.label,
    KdbxGroup() => object.name.get(),
    _ => null,
  };

  /// One of them can be null, but not both.
  static List<ValueDifference> _valuesOf(KdbxObject? old, KdbxObject? object) {
    final values = [
      if (old is KdbxEntry? && object is KdbxEntry?) ...[
        ..._compareFields(old, object),
        ..._compareAttachments(old, object),
      ] else if (old is KdbxGroup? && object is KdbxGroup?) ...[
        ..._compareText(
          ComparedValue.name,
          old?.name.get(),
          object?.name.get(),
        ),
        ..._compareText(
          ComparedValue.notes,
          old?.notes.get(),
          object?.notes.get(),
        ),
      ],
      ..._compareText(ComparedValue.tags, _tagsOf(old), _tagsOf(object)),
    ];
    if (old == null || object == null) {
      return values;
    }
    if (_iconOf(old) != _iconOf(object)) {
      values.add(const ValueDifference(ComparedValue.icon));
    }
    if (_expiryOf(old) != _expiryOf(object)) {
      values.add(const ValueDifference(ComparedValue.expiry));
    }
    if (_isProtectedDifferently(old, object) ||
        !const DeepCollectionEquality().equals(
          _otherOf(old),
          _otherOf(object),
        )) {
      values.add(const ValueDifference(ComparedValue.other));
    }
    // Every other change adds the previous version to the history.
    if (values.isEmpty &&
        old is KdbxEntry &&
        object is KdbxEntry &&
        !const SetEquality<DateTime?>().equals(
          _versionsOf(old),
          _versionsOf(object),
        )) {
      values.add(const ValueDifference(ComparedValue.history));
    }
    return values;
  }

  static List<ValueDifference> _compareFields(KdbxEntry? old, KdbxEntry? now) {
    final keys = {
      ...?now?.stringEntries.map((field) => field.key),
      ...?old?.stringEntries.map((field) => field.key),
    };
    return [
      for (final key in keys) ...[
        ..._compareValue(
          ComparedValue.field,
          old?.getString(key),
          now?.getString(key),
          name: key.key,
        ),
      ],
    ];
  }

  static List<ValueDifference> _compareAttachments(
    KdbxEntry? old,
    KdbxEntry? now,
  ) {
    final keys = {
      ...?now?.binaryEntries.map((attachment) => attachment.key),
      ...?old?.binaryEntries.map((attachment) => attachment.key),
    };
    final differences = <ValueDifference>[];
    for (final key in keys) {
      final before = old?.getBinary(key);
      final after = now?.getBinary(key);
      if (before != null && after != null && before.valueEqual(after)) {
        continue;
      }
      differences.add(
        ValueDifference(
          ComparedValue.attachment,
          name: key.key,
          before: before == null ? null : PlainValue(key.key),
          after: after == null ? null : PlainValue(key.key),
        ),
      );
    }
    return differences;
  }

  static List<ValueDifference> _compareText(
    ComparedValue value,
    String? before,
    String? after,
  ) => _compareValue(
    value,
    before == null ? null : PlainValue(before),
    after == null ? null : PlainValue(after),
  );

  static bool _isProtectedDifferently(KdbxObject old, KdbxObject object) =>
      old is KdbxEntry &&
      object is KdbxEntry &&
      object.stringEntries.any((field) {
        final before = old.getString(field.key);
        return _bytesOf(before).isNotEmpty &&
            _bytesOf(field.value).isNotEmpty &&
            before is ProtectedValue != field.value is ProtectedValue;
      });

  /// An empty value is the same as none. For whether a value is protected, see
  /// [_isProtectedDifferently].
  static List<ValueDifference> _compareValue(
    ComparedValue value,
    StringValue? before,
    StringValue? after, {
    String? name,
  }) {
    final old = _bytesOf(before);
    final now = _bytesOf(after);
    return [
      if (!ByteUtils.eq(old, now)) ...[
        ValueDifference(
          value,
          name: name,
          before: old.isEmpty ? null : before,
          after: now.isEmpty ? null : after,
        ),
      ],
    ];
  }

  /// A protected value is not necessarily valid text.
  static Uint8List _bytesOf(StringValue? value) => value is ProtectedValue
      ? value.binaryValue
      : utf8.encode(value?.getText() ?? CharConstants.empty);

  static String? _tagsOf(KdbxObject? object) => switch (object) {
    KdbxEntry() => object.tags.get(),
    KdbxGroup() => object.tags.get(),
    _ => null,
  };

  static Object? _iconOf(KdbxObject object) {
    final custom = object.customIconUuid.get();
    return custom == null || custom.uuid.isEmpty || custom.isNil
        ? object.icon.get()
        : custom;
  }

  /// The date is meaningless unless it is used.
  static DateTime? _expiryOf(KdbxObject object) =>
      object.times.expires.get() == true ? object.times.expiryTime.get() : null;

  static Set<DateTime?> _versionsOf(KdbxEntry entry) => {
    for (final version in entry.history) ...{
      version.times.lastModificationTime.get(),
    },
  };

  @NonNls
  static List<Object?> _otherOf(KdbxObject object) => [
    if (object is KdbxEntry) ...[
      Map.fromEntries(object.customData.entries),
    ],
    [
      for (final element in object.node.childElements) ...[
        if (!_handled.contains(element.name.local) ||
            (object is KdbxGroup && element.name.local == 'CustomData')) ...[
          ?_describe(element),
        ],
      ],
    ].sorted((a, b) => a.compareTo(b)),
  ];

  /// The content without the way it is written: programs do not agree on line
  /// breaks, the order of elements, and how to write a yes or no.
  ///
  /// Null for an element which means the same as a missing one.
  @NonNls
  static String? _describe(XmlElement element) {
    final name = element.name.local;
    final elements = element.childElements.toList();
    // Unlike sort, this keeps the order of elements with the same name.
    mergeSort(
      elements,
      compare: (a, b) => a.name.local.compareTo(b.name.local),
    );
    final children = [
      for (final child in elements) ...[
        ?_describe(child),
      ],
    ];
    if (name == 'CustomData') {
      // Its items have the same name, but are a map.
      children.sort();
    }
    final text = elements.isEmpty ? element.innerText : CharConstants.empty;
    final lowerCase = text.trim().toLowerCase();
    if (children.isEmpty &&
        (lowerCase.isEmpty ||
            lowerCase == 'null' ||
            (name == 'QualityCheck' && lowerCase == 'true') ||
            (name == 'DataTransferObfuscation' && lowerCase == '0'))) {
      return null;
    }
    return json.encode([
      name,
      {'true', 'false'}.contains(lowerCase) ? lowerCase : text,
      children,
    ]);
  }

  List<ValueDifference> _compareSettings() {
    final old = before.body.meta;
    final now = after.body.meta;
    return [
      ..._compareText(
        ComparedValue.name,
        old.databaseName.get(),
        now.databaseName.get(),
      ),
      ..._compareText(
        ComparedValue.notes,
        old.databaseDescription.get(),
        now.databaseDescription.get(),
      ),
      ..._compareText(
        ComparedValue.defaultUserName,
        old.defaultUserName.get(),
        now.defaultUserName.get(),
      ),
      // Icons are only worth mentioning where they are used.
      if (!const DeepCollectionEquality().equals(
        _otherSettings(old),
        _otherSettings(now),
      )) ...[
        const ValueDifference(ComparedValue.other),
      ],
    ];
  }

  static List<Object?> _otherSettings(KdbxMeta meta) => [
    Map.fromEntries(
      meta.customData.entries.where(
        (item) =>
            item.key != saveCountKey &&
            !item.key.startsWith(cloudAttachmentKeyPrefix) &&
            !item.key.startsWith(earlierMovesKeyPrefix),
      ),
    ),
    meta.historyMaxItems.get(),
    meta.historyMaxSize.get(),
    // Deleting the first entry creates the recycle bin, which sets this.
    meta.recycleBinEnabled.get() == false,
  ];
}
