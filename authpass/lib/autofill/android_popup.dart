import 'dart:async';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The native service holds only display labels and request-scoped row numbers.
/// Keep one active menu. No handle can keep a closed vault alive.
class AndroidPopupSession {
  AndroidPopupSession(this._bloc) {
    _channel.setMethodCallHandler(_handle);
    _files = _bloc.openedFilesChanged.listen(_watch);
  }

  @NonNls
  static const _channel = OptionalMethodChannel('app.authpass/popup/v1');
  final KdbxBloc _bloc;
  late final StreamSubscription<OpenedKdbxFiles> _files;
  final _edits = <StreamSubscription<Object?>>[];
  AppLocalizations? localizations;
  final _choices = <_Choice>[];
  int? _request;
  bool? _wasOpen;

  @NonNls
  void _watch(OpenedKdbxFiles files) {
    _invalidate();
    _stopWatching();
    for (final opened in files.values) {
      _edits.add(
        opened.kdbxFile.dirtyObjectsChanged.listen((_) => _invalidate()),
      );
    }
    // Saving or refreshing an open file also updates openedFilesChanged.
    // Invalidate its rows, but never renew an expired or revoked session
    // until the vaults have been closed and opened again.
    final open = files.length > 0;
    if (_wasOpen != open) {
      _wasOpen = open;
      unawaited(_channel.invokeMethod<void>('open', open));
    }
  }

  void _stopWatching() {
    for (final sub in _edits) {
      unawaited(sub.cancel());
    }
    _edits.clear();
  }

  @NonNls
  void _invalidate() {
    _request = null;
    _choices.clear();
    unawaited(_channel.invokeMethod<void>('invalidate'));
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_files.cancel());
    _stopWatching();
    _invalidate();
  }

  @NonNls
  Future<Object?> _handle(MethodCall call) async {
    try {
      final args = call.arguments as Map<Object?, Object?>;
      final id = args['id'] as int;
      switch (call.method) {
        case 'matches':
          return _matches(id, args.cast<String, dynamic>());
        case 'resolve':
          return _resolve(id, args['index'] as int);
      }
    } catch (_) {
      // Never forward an entry-bearing exception through the channel.
      _invalidate();
    }
    return null;
  }

  Iterable<KdbxEntry> _eligible(AndroidAutofillRequest request) sync* {
    for (final opened in _bloc.openedFiles.values) {
      final file = opened.kdbxFile;
      if (!opened.openedFile.autofillEnabledOrDefault ||
          file.duplicateUuidsOnOpen.isNotEmpty) {
        continue;
      }
      for (final entry in file.body.rootGroup.getAllEntries()) {
        if (!entry.isRemovedByMerge &&
            !entry.isInRecycleBin() &&
            request.matchesPreview(entry)) {
          yield entry;
        }
      }
    }
  }

  static bool _present(StringValue? value) => switch (value) {
    ProtectedValue() => value.valueLength > 0,
    PlainValue() => value.text?.isNotEmpty ?? false,
    _ => false,
  };

  @NonNls
  Map<String, Object>? _matches(int id, Map<String, dynamic> args) {
    _request = null;
    _choices.clear();
    final loc = localizations;
    final request = AndroidAutofillRequest.fromMetadata(args);
    final target = request.matchTarget;
    if (loc == null || target == null) {
      return null;
    }
    final labels = <String>{};
    for (final entry in _eligible(request)) {
      if (!_present(entry.getString(KdbxKeyCommon.PASSWORD)) ||
          (args['username'] == true &&
              !_present(entry.getString(KdbxKeyCommon.USER_NAME)))) {
        continue;
      }
      final label = _label(entry);
      if (label == null) {
        continue;
      }
      if (!labels.add(label)) {
        _choices.clear();
        return null;
      }
      if (_choices.length < 3) {
        _choices.add(_Choice(request, entry, label, args['username'] == true));
      }
    }
    if (_choices.isEmpty) {
      return null;
    }
    _request = id;
    return {
      'id': id,
      'labels': _choices.map((choice) => choice.label).toList(),
      'title': loc.autofillConfirmTitle,
      'warning': loc.autofillWarning,
      'requester': loc.autofillRequester,
      'destination': loc.autofillDestination,
      'target': target,
      'share': loc.autofillConfirmOnce,
      'cancel': loc.cancel,
    };
  }

  @NonNls
  static String? _label(KdbxEntry entry) {
    final title = entry.getString(KdbxKeyCommon.TITLE);
    final user = entry.getString(KdbxKeyCommon.USER_NAME);
    if (title == null || title is ProtectedValue) {
      return null;
    }
    final name = title.getText()?.trim() ?? '';
    final unsafe = RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069@]');
    if (name.isEmpty ||
        name.length > 48 ||
        name.contains(RegExp(r'[/\\]')) ||
        unsafe.hasMatch(name)) {
      return null;
    }
    if (user == null || user is ProtectedValue) {
      return name;
    }
    final local = user.getText()?.split('@').first ?? '';
    if (local.length < 3 || unsafe.hasMatch(local)) {
      return name;
    }
    return '$name · ${String.fromCharCode(local.runes.first)}•••';
  }

  @NonNls
  Map<String, String>? _resolve(int id, int index) {
    if (_request != id || index < 0 || index >= _choices.length) {
      return null;
    }
    final choice = _choices[index];
    _request = null;
    _choices.clear();
    final entry = choice.reference.target;
    if (entry == null ||
        !_eligible(choice.request).any((item) => identical(item, entry)) ||
        _label(entry) != choice.label ||
        entry.times.lastModificationTime.get() != choice.modified) {
      return null;
    }
    final password = entry.getString(KdbxKeyCommon.PASSWORD)?.getText();
    if (password == null || password.isEmpty) {
      return null;
    }
    final username = choice.username
        ? entry.getString(KdbxKeyCommon.USER_NAME)?.getText()
        : null;
    if (choice.username && (username == null || username.isEmpty)) {
      return null;
    }
    return {
      if (username != null) ...{'username': username},
      'password': password,
    };
  }
}

class _Choice {
  _Choice(this.request, KdbxEntry entry, this.label, this.username)
    : reference = WeakReference(entry),
      modified = entry.times.lastModificationTime.get();

  final WeakReference<KdbxEntry> reference;
  final DateTime? modified;
  final AndroidAutofillRequest request;
  final String label;
  final bool username;
}
