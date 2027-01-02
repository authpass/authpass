import 'dart:convert';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:synchronized/synchronized.dart';

final _logger = Logger('authpass.storage_account_records');

/// Windows only allows 2560 bytes for the list of accounts.
class TooManyAccountsException extends ExceptionWithMessage {
  TooManyAccountsException() : super('There are too many accounts.'); // NON-NLS
}

/// The account isn't in the list of accounts, or no longer.
class RemovedAccountException extends ExceptionWithMessage {
  RemovedAccountException() : super('There is no such account.'); // NON-NLS
}

/// A record which is there, but which nobody can read. It must not be taken for
/// an empty one.
class UnreadableAccountsException extends ExceptionWithMessage {
  UnreadableAccountsException()
    : super('The list of accounts is not readable.'); // NON-NLS
}

/// What the encrypted storage of the system has about the accounts of storages:
///
/// * the sign-in of each further account. Those of the first ones are in the
///   record which all storages share, see `CloudStorageHelper`.
/// * the [StorageAccount] of each account, also of the first ones.
/// * a list with the ids of all further accounts. The system can't list records,
///   so this is the only way to find them.
/// * a second list with the ids which are being added or removed. AuthPass can be
///   closed between two writes, and [removeLeftovers] then finds what is left.
///
/// Everything here throws if the system can't read or write a record, for
/// example because the keyring is locked.
class StorageAccountRecords {
  StorageAccountRecords(this._openRecord, this._lock);

  final Future<BiometricStorageFile> Function(String name) _openRecord;

  /// Shared with the other records, so that each write waits for the one before.
  final Lock _lock;

  /// So many fit into the list on Windows, with the longest name of a storage.
  static const maxAccounts = 40;

  @NonNls
  static const _list = 'CloudAccounts';
  @NonNls
  static const _unfinishedList = 'CloudAccountsUnfinished';

  /// Some systems use the name for a file, where a colon isn't always allowed.
  @NonNls
  static String _signInRecord(String id) => 'CloudSignIn-${_safe(id)}';
  @NonNls
  static String _accountRecord(String id) => 'CloudAccount-${_safe(id)}';
  @NonNls
  static String _safe(String id) => id.replaceAll(':', '-');

  /// The ids of all further accounts, in the order in which they were added.
  Future<List<String>> loadIds() => _lock.synchronized(() => _readList(_list));

  /// Null if nothing is known about the account.
  Future<StorageAccount?> loadAccount(String id) =>
      _lock.synchronized(() async {
        final stored = await _read(_accountRecord(id));
        return stored == null ? null : StorageAccount.fromStored(stored);
      });

  Future<void> saveAccount(String id, StorageAccount account) =>
      _lock.synchronized(
        () => _write(_accountRecord(id), account.toStored()),
      );

  Future<void> deleteAccount(String id) =>
      _lock.synchronized(() => _delete(_accountRecord(id)));

  /// Only for further accounts.
  Future<String?> loadSignIn(String id) =>
      _lock.synchronized(() => _read(_signInRecord(id)));

  /// Replaces the sign-in of an account which is there. Somebody can remove it
  /// while it is signing in or renewing its access. What arrives after that
  /// throws a [RemovedAccountException], as nothing could find the record again.
  Future<void> saveSignIn(String id, String signIn) =>
      _lock.synchronized(() async {
        if (!(await _readList(_list)).contains(id)) {
          throw RemovedAccountException();
        }
        await _write(_signInRecord(id), signIn);
      });

  Future<void> deleteSignIn(String id) =>
      _lock.synchronized(() => _delete(_signInRecord(id)));

  /// Throws if [add] would have no place for another account. Call it before
  /// somebody signs in.
  Future<void> checkSpace() => _lock.synchronized(() async {
    _throwIfFull(await _readList(_list));
  });

  /// Adds the further account [id], which only exists once it is in the list. If
  /// that fails, everything is as before. Only if writing the list fails but has
  /// an effect, and undoing it fails as well, the account is there at the next
  /// start.
  Future<void> add(
    String id, {
    required StorageAccount account,
    required String signIn,
  }) => _lock.synchronized(() async {
    assert(CloudStorageProvider.isFurtherAccount(id));
    final ids = await _readList(_list);
    if (ids.contains(id)) {
      throw StateError('The account already exists.');
    }
    _throwIfFull(ids);
    await _setUnfinished(id, true);
    try {
      await _write(_signInRecord(id), signIn);
      await _write(_accountRecord(id), account.toStored());
      await _writeList(_list, [...ids, id]);
    } catch (_) {
      await _undoAdding(id);
      rethrow;
    }
    await _finished(id);
  });

  Future<void> _undoAdding(String id) async {
    try {
      // A write can fail and still have an effect.
      final ids = await _readList(_list);
      if (ids.remove(id)) {
        await _writeList(_list, ids);
      }
      await _deleteRecords(id);
      await _setUnfinished(id, false);
    } catch (e) {
      // The next start tries it again.
      _logger.warning('Unable to undo adding an account (${e.runtimeType}).');
    }
  }

  /// Removes the further account [id] with everything about it.
  Future<void> remove(String id) => _lock.synchronized(() async {
    final ids = await _readList(_list);
    await _setUnfinished(id, true);
    if (ids.remove(id)) {
      await _writeList(_list, ids);
    }
    try {
      await _deleteRecords(id);
    } catch (e) {
      // The account is gone, and the next start deletes the rest.
      _logger.warning('Unable to delete an account (${e.runtimeType}).');
      return;
    }
    await _finished(id);
  });

  /// Deletes what was left because AuthPass was closed while it added or removed
  /// an account. Does nothing if it can't read both lists.
  Future<void> removeLeftovers() => _lock.synchronized(() async {
    final unfinished = await _readList(_unfinishedList);
    if (unfinished.isEmpty) {
      return;
    }
    final ids = await _readList(_list);
    for (final id in unfinished) {
      if (!ids.contains(id)) {
        await _deleteRecords(id);
      }
      await _setUnfinished(id, false);
    }
  });

  static void _throwIfFull(List<String> ids) {
    if (ids.length >= maxAccounts) {
      throw TooManyAccountsException();
    }
  }

  Future<void> _deleteRecords(String id) async {
    await _delete(_signInRecord(id));
    await _delete(_accountRecord(id));
  }

  Future<void> _setUnfinished(String id, bool isUnfinished) async {
    final ids = await _readList(_unfinishedList);
    if (ids.contains(id) == isUnfinished) {
      return;
    }
    await _writeList(_unfinishedList, [
      for (final other in ids) ...[
        if (other != id) ...[
          other,
        ],
      ],
      if (isUnfinished) ...[
        id,
      ],
    ]);
  }

  /// All that matters is done by now, so this must not look like an error.
  Future<void> _finished(String id) async {
    try {
      await _setUnfinished(id, false);
    } catch (e) {
      _logger.warning('Unable to finish an account (${e.runtimeType}).');
    }
  }

  Future<String?> _read(String name) async =>
      await (await _openRecord(name)).read();

  Future<void> _write(String name, String content) async =>
      await (await _openRecord(name)).write(content);

  Future<void> _delete(String name) async =>
      await (await _openRecord(name)).delete();

  Future<List<String>> _readList(String name) async {
    final stored = await _read(name);
    if (stored == null) {
      return [];
    }
    try {
      return [...(json.decode(stored) as List<dynamic>).cast<String>()];
    } catch (_) {
      throw UnreadableAccountsException();
    }
  }

  /// The sign-ins are in their own records, so an empty list isn't needed.
  Future<void> _writeList(String name, List<String> ids) =>
      ids.isEmpty ? _delete(name) : _write(name, json.encode(ids));
}
