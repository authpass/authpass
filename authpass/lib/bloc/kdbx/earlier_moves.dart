import 'dart:convert';

import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:kdbx/kdbx.dart';

typedef EarlierMove = ({DateTime time, KdbxUuid? from});

/// Notes in the custom data of a vault about where something was before its
/// last move, which is all that a vault knows by itself.
///
/// An entry keeps this in its versions as long as there is room. A group has
/// no versions.
class EarlierMoves {
  const EarlierMoves._();

  /// So many are kept for each group or entry.
  static const max = 10;

  /// Keeps where [object] was before its last move, which another move is about
  /// to replace. Not if the vault keeps no older versions at all.
  static void keepLast(KdbxObject object) {
    final limit = object.file.body.meta.historyMaxItems.get();
    final moved = object.times.locationChanged.get();
    if (limit == 0 ||
        moved == null ||
        moved == object.times.creationTime.get() ||
        object is KdbxEntry && object.keepLastMove()) {
      return;
    }
    final time = inSeconds(moved);
    final moves = [
      for (final move in of(object)) ...[
        if (move.time != time) ...[move],
      ],
      (time: time, from: object.previousParentGroup.get()),
    ];
    if (moves.length > max) {
      // The first one says where this was all the time before.
      moves.removeAt(1);
    }
    // Knowing moves is no reason to turn a KDBX 4.0 file into 4.1.
    object.file.body.meta.customData.setKeepingVersion(
      _keyOf(object),
      _write(moves),
    );
  }

  /// The noted moves of [object], the last one at the end.
  static List<EarlierMove> of(KdbxObject object) =>
      switch (object.file.body.meta.customData[_keyOf(object)]) {
        final notes? => _read(notes),
        null => const [],
      };

  static String _keyOf(KdbxObject object) =>
      earlierMovesKeyPrefix + object.uuid.uuid;

  /// As precise as a saved vault.
  static DateTime inSeconds(DateTime time) => _timeOf(_secondsOf(time));

  static int _secondsOf(DateTime time) =>
      time.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;

  static DateTime _timeOf(int seconds) => DateTime.fromMillisecondsSinceEpoch(
    seconds * Duration.millisecondsPerSecond,
    isUtc: true,
  );

  /// The last move comes first. If two devices have different notes and the
  /// vault has no dates for them, the greater text wins, which then is the
  /// newer one.
  static String _write(List<EarlierMove> moves) => json.encode([
    for (final (:time, :from) in moves.reversed) ...[
      [_secondsOf(time), ?from?.uuid],
    ],
  ]);

  static List<EarlierMove> _read(String notes) {
    try {
      return [
        for (final move in (json.decode(notes) as List<dynamic>).reversed) ...[
          switch (move) {
            [final int seconds] => (time: _timeOf(seconds), from: null),
            [final int seconds, final String from] => (
              time: _timeOf(seconds),
              from: KdbxUuid(from),
            ),
            _ => throw const FormatException(),
          },
        ],
      ];
    } catch (_) {
      // Another program can have written anything.
      return const [];
    }
  }
}
