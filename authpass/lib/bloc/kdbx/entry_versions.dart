import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Something in an entry which only makes sense as a whole, and which can be
/// taken from an older version of it.
@immutable
sealed class EntryPart {
  const EntryPart();

  bool isIn(KdbxEntry entry);

  /// Whether two versions of an entry have the same.
  bool isSame(KdbxEntry a, KdbxEntry b);

  /// Makes this the same in [to] as it is in [from], also if that has none.
  void copy(KdbxEntry from, KdbxEntry to);

  /// The parts which are in one of [versions].
  static Set<EntryPart> of(Iterable<KdbxEntry> versions) => {
    for (final version in versions) ...{
      for (final field in version.stringEntries) ...{
        _ofField(field.key),
      },
      for (final attachment in version.binaryEntries) ...{
        AttachmentPart(attachment.key),
      },
    },
  };

  /// The parts which [a] and [b] don't have in common, the important ones
  /// first. The star of a favorite is none.
  static List<EntryPart> different(KdbxEntry a, KdbxEntry b) =>
      [
            ...of([a, b]),
            const TagsPart(),
            const IconPart(),
            const ExpiryPart(),
          ]
          .where((part) => !part.isSame(a, b))
          .sortedBy(
            (part) => switch (part) {
              FieldPart(key: KdbxKeyCommon.PASSWORD) => 0,
              CodePart() => 1,
              PasskeyPart() => 2,
              FieldPart(key: KdbxKeyCommon.USER_NAME) => 3,
              FieldPart(key: KdbxKeyCommon.TITLE) => 4,
              FieldPart() => 5,
              AttachmentPart() => 6,
              TagsPart() || IconPart() || ExpiryPart() => 7,
            },
          )
          .toList();

  static EntryPart _ofField(KdbxKey key) => KdbxPasskey.isField(key)
      ? const PasskeyPart()
      : CodePart._keys.contains(key)
      ? const CodePart()
      : FieldPart(key);
}

/// What is stored in one or several fields.
sealed class _FieldsPart extends EntryPart {
  const _FieldsPart();

  Iterable<KdbxKey> get keys;

  @override
  bool isIn(KdbxEntry entry) =>
      keys.any((key) => _bytesOf(entry.getString(key)).isNotEmpty);

  /// Whether a value is protected makes no difference, and neither does an
  /// empty one instead of none.
  @override
  bool isSame(KdbxEntry a, KdbxEntry b) => keys.every(
    (key) => ByteUtils.eq(
      _bytesOf(a.getString(key)),
      _bytesOf(b.getString(key)),
    ),
  );

  @override
  void copy(KdbxEntry from, KdbxEntry to) {
    for (final key in keys) {
      final value = from.getString(key);
      if (ByteUtils.eq(_bytesOf(value), _bytesOf(to.getString(key)))) {
        continue;
      }
      if (_isDamaged(to.getString(key)) || _isDamaged(value)) {
        // Setting it would compare both as text.
        to.removeString(key);
      }
      to.setString(key, value);
    }
  }

  /// A protected value is not necessarily valid text.
  static Uint8List _bytesOf(StringValue? value) => value is ProtectedValue
      ? value.binaryValue
      : utf8.encode(value?.getText() ?? CharConstants.empty);

  static bool _isDamaged(StringValue? value) {
    try {
      value?.getText();
      return false;
    } on FormatException {
      return true;
    }
  }
}

class FieldPart extends _FieldsPart {
  const FieldPart(this.key);

  final KdbxKey key;

  @override
  Iterable<KdbxKey> get keys => [key];

  @override
  bool operator ==(Object other) => other is FieldPart && other.key == key;

  @override
  int get hashCode => key.hashCode;

  /// Whoever named the field may have written something private.
  @NonNls
  @override
  String toString() => 'FieldPart';
}

/// The one-time code, with everything that says how to make it.
class CodePart extends _FieldsPart {
  const CodePart();

  static final _keys = [...KdbxTotp.fields, KdbxTotp.settings];

  @override
  Iterable<KdbxKey> get keys => _keys;
}

/// The passkey. Its fields are useless without each other.
class PasskeyPart extends _FieldsPart {
  const PasskeyPart();

  @override
  Iterable<KdbxKey> get keys => KdbxPasskey.fields;
}

class AttachmentPart extends EntryPart {
  const AttachmentPart(this.name);

  final KdbxKey name;

  @override
  bool isIn(KdbxEntry entry) => entry.getBinary(name) != null;

  @override
  bool isSame(KdbxEntry a, KdbxEntry b) {
    final first = a.getBinary(name);
    final second = b.getBinary(name);
    return first == null || second == null
        ? first == second
        : first.valueEqual(second);
  }

  @override
  void copy(KdbxEntry from, KdbxEntry to) {
    if (isSame(from, to)) {
      return;
    }
    if (isIn(to)) {
      to.removeBinary(name);
    }
    if (from.getBinary(name) case final attachment?) {
      to.createBinary(
        isProtected: attachment.isProtected,
        name: name.key,
        bytes: attachment.value,
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is AttachmentPart && other.name == name;

  @override
  int get hashCode => Object.hash(AttachmentPart, name);

  @NonNls
  @override
  String toString() => 'AttachmentPart';
}

class TagsPart extends EntryPart {
  const TagsPart();

  @override
  bool isIn(KdbxEntry entry) => entry.otherTags.isNotEmpty;

  @override
  bool isSame(KdbxEntry a, KdbxEntry b) =>
      const ListEquality<String>().equals(a.otherTags, b.otherTags);

  @override
  void copy(KdbxEntry from, KdbxEntry to) {
    if (!isSame(from, to)) {
      final isFavorite = to.isFavorite;
      to.tags.set(joinTagNames(from.otherTags));
      to.setFavorite(isFavorite);
    }
  }
}

class IconPart extends EntryPart {
  const IconPart();

  @override
  bool isIn(KdbxEntry entry) => true;

  @override
  bool isSame(KdbxEntry a, KdbxEntry b) => _of(a) == _of(b);

  static Object? _of(KdbxEntry entry) => _customOf(entry) ?? entry.icon.get();

  /// Null if the vault doesn't have the picture any more.
  static KdbxUuid? _customOf(KdbxEntry entry) {
    final uuid = entry.customIconUuid.get();
    return entry.file.body.meta.customIcons[uuid]?.uuid;
  }

  @override
  void copy(KdbxEntry from, KdbxEntry to) {
    if (isSame(from, to)) {
      return;
    }
    if (from.icon.get() case final icon? when icon != to.icon.get()) {
      to.icon.set(icon);
    }
    final custom = _customOf(from);
    to.customIcon = custom == null
        ? null
        : to.file.body.meta.customIcons[custom];
  }
}

class ExpiryPart extends EntryPart {
  const ExpiryPart();

  static DateTime? of(KdbxEntry entry) =>
      entry.times.expires.get() == true ? entry.times.expiryTime.get() : null;

  @override
  bool isIn(KdbxEntry entry) => of(entry) != null;

  @override
  bool isSame(KdbxEntry a, KdbxEntry b) => of(a) == of(b);

  @override
  void copy(KdbxEntry from, KdbxEntry to) {
    if (isSame(from, to)) {
      return;
    }
    final expiry = of(from);
    // The times alone don't count as a change of the entry.
    to.modify(() {
      to.times.expires.set(expiry != null);
      if (expiry != null) {
        to.times.expiryTime.set(expiry);
      }
    });
  }
}

/// What a part of an entry was for some time.
class EarlierValue {
  const EarlierValue({
    required this.version,
    required this.since,
    required this.until,
  });

  /// The last version of the entry which had it.
  final KdbxEntry version;

  /// Null if the versions from before are gone.
  final DateTime? since;

  /// When something else took its place.
  final DateTime until;
}

extension EntryVersions on KdbxEntry {
  DateTime get versionTime =>
      times.lastModificationTime.get() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  /// All versions, the current one last. A merge adds older ones at the end of
  /// the [history].
  List<KdbxEntry> get versions {
    final older = history.toList();
    mergeSort(
      older,
      compare: (a, b) => a.versionTime.compareTo(b.versionTime),
    );
    return [...older, this];
  }

  /// What [part] was before, the last one first. Without what it is now, and
  /// each value only once.
  List<EarlierValue> earlierValues(EntryPart part) {
    final versions = this.versions;
    final values = <EarlierValue>[];
    var first = 0;
    for (var i = 1; i < versions.length; i++) {
      final before = versions[i - 1];
      if (part.isSame(before, versions[i])) {
        continue;
      }
      if (part.isIn(before)) {
        final since = versions[first].versionTime;
        values.add(
          EarlierValue(
            version: before,
            since: first > 0 || since == times.creationTime.get()
                ? since
                : null,
            until: versions[i].versionTime,
          ),
        );
      }
      first = i;
    }
    final different = <EarlierValue>[];
    for (final value in values.reversed) {
      if (!part.isSame(value.version, this) &&
          !different.any(
            (other) => part.isSame(other.version, value.version),
          )) {
        different.add(value);
      }
    }
    return different;
  }

  /// How often something changed which this can show. A move or a star also
  /// adds to the [history].
  int get changeCount {
    final versions = this.versions;
    var count = 0;
    for (var i = 1; i < versions.length; i++) {
      if (EntryPart.different(versions[i - 1], versions[i]).isNotEmpty) {
        count++;
      }
    }
    return count;
  }

  /// A version which has everything as it is now.
  KdbxEntry copyAsVersion() => KdbxEntry.read(
    ctx,
    parent,
    toXml(),
    isHistoryEntry: true,
  )..file = file;

  /// So many moves are kept between two changes. Each takes the place of an
  /// older version once the [history] is full.
  static const _maxMoves = 5;

  /// Keeps where this was before its last move, which another move is about to
  /// replace. Not if there is no room for it now.
  void keepLastMove() {
    final max = file.body.meta.historyMaxItems.get();
    final moved = times.locationChanged.get();
    if (moved == null ||
        moved == times.creationTime.get() ||
        (max != null && max >= 0 && history.length >= max) ||
        history.any(
          (version) => version.times.locationChanged.get() == moved,
        )) {
      return;
    }
    final kept = history
        .where(
          (version) =>
              version.versionTime == versionTime &&
              EntryPart.different(version, this).isEmpty,
        )
        .sortedBy(
          (version) =>
              version.times.locationChanged.get() ?? version.versionTime,
        );
    if (kept.length >= _maxMoves) {
      // The first one says where this was all the time before.
      history.remove(kept[1]);
    }
    history.add(copyAsVersion());
  }

  /// Whether there was no room for some moves, so that others don't follow each
  /// other. Nobody can see that if another app didn't keep them.
  bool get mayMissMoves {
    final max = file.body.meta.historyMaxItems.get();
    if (max != null && max >= 0 && history.length >= max) {
      return true;
    }
    final sameTime = <DateTime, int>{};
    for (final version in history) {
      sameTime.update(version.versionTime, (it) => it + 1, ifAbsent: () => 1);
    }
    return sameTime.values.any((count) => count >= _maxMoves);
  }

  bool _hasVersion(KdbxEntry version) => history.any(
    (other) =>
        other == version ||
        other.versionTime == version.versionTime &&
            other.times.locationChanged.get() ==
                version.times.locationChanged.get() &&
            EntryPart.different(other, version).isEmpty,
  );

  /// Keeps [version], which was just replaced. The entry does so by itself with
  /// the first change after saving, but not with those which follow.
  void keepVersion(KdbxEntry version) {
    if (file.body.meta.historyMaxItems.get() != 0 && !_hasVersion(version)) {
      history.add(version);
    }
  }

  /// Brings back those of [versions] which had to make room for a change that
  /// was undone. Until the next change, there can be more than the limit.
  void restoreVersions(Iterable<KdbxEntry> versions) {
    final lost = [
      for (final version in versions) ...[
        if (!_hasVersion(version)) ...[version],
      ],
    ];
    history.insertAll(0, lost);
  }
}
