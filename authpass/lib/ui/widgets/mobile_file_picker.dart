import 'dart:typed_data';

import 'package:authpass/autofill/android_popup.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

typedef PickedDocument = ({FileInfo info, String path, Uint8List bytes});

/// One trip to the platform picker. Only the original departure can
/// preserve this selection. Screen off or a second lock invalidates it.
class MobileFilePicker {
  MobileFilePicker(BuildContext context)
    : _lock = context.read<AndroidCredentialLock?>();

  final AndroidCredentialLock? _lock;
  late final int? _epoch = _lock?.pickerEpoch;

  bool get isCurrent => _epoch == _lock?.pickerEpoch;

  Future<PickedDocument?> pick(
    BuildContext context, {
    bool verifyingDraft = false,
  }) async {
    final epoch = _epoch;
    final notify = epoch != null || verifyingDraft;
    if (notify) {
      await AndroidPopupSession.pickingFile(true);
    }
    final PickedDocument? selected;
    try {
      if (!context.mounted || !isCurrent) {
        return null;
      }
      selected = await FilePickerWritable().openFile<PickedDocument?>((
        info,
        file,
      ) async {
        if (!context.mounted || !isCurrent) {
          return null;
        }
        // The plugin deletes its temporary file when this callback returns.
        return (info: info, path: file.path, bytes: await file.readAsBytes());
      });
    } finally {
      if (notify) {
        await AndroidPopupSession.pickingFile(false);
      }
    }
    if (epoch != null && !await _lock!.canUseSelection(epoch)) {
      return null;
    }
    return context.mounted && isCurrent ? selected : null;
  }
}
