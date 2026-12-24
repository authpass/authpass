import 'dart:typed_data';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/kdbx4_upgrade.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/utils/dialog_utils.dart';
// The dialog has to use the same Material library as AuthPassApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart' show KdbxFile;

enum Kdbx4UpgradeChoice {
  copyFirst,
  withoutCopy,
}

/// Explains the upgrade and asks whether to save a copy first.
class Kdbx4UpgradeDialog extends StatelessWidget {
  const Kdbx4UpgradeDialog({super.key});

  static Future<Kdbx4UpgradeChoice?> show(BuildContext context) =>
      showDialog<Kdbx4UpgradeChoice>(
        context: context,
        routeSettings: const RouteSettings(name: '/dialog/kdbx4Upgrade'),
        builder: (context) => const Kdbx4UpgradeDialog(),
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.kdbx4UpgradeDialogTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Text(loc.kdbx4UpgradeDialogMessage),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(matLoc.cancelButtonLabel),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(Kdbx4UpgradeChoice.withoutCopy),
          child: Text(loc.kdbx4UpgradeWithoutCopyAction),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(Kdbx4UpgradeChoice.copyFirst),
          child: Text(loc.kdbx4UpgradeCopyAction),
        ),
      ],
    );
  }
}

/// Shows a progress indicator with a label while a task is running.
typedef RunWithProgress =
    Future<void> Function(Future<void> Function() task, String label);

typedef SaveDatabaseCopy =
    Future<SaveCopyResult> Function({
      required FileSource source,
      required Uint8List bytes,
      required String confirmButtonText,
    });

/// Upgrades [file] to KDBX 4 if the user agrees, and tells them the result.
Future<void> offerKdbx4Upgrade(
  BuildContext context, {
  required KdbxBloc kdbxBloc,
  required KdbxFile file,
  required RunWithProgress runWithProgress,
  SaveDatabaseCopy saveCopy = saveDatabaseCopy,
}) async {
  final loc = AppLocalizations.of(context);

  Future<void> showFailure(String message) => DialogUtils.showSimpleAlertDialog(
    context,
    loc.kdbx4UpgradeFailedTitle,
    message,
    routeAppend: 'kdbx4UpgradeFailed',
  );

  try {
    // Do not ask anything if it is not possible anyway.
    kdbxBloc.checkKdbx4Upgrade(file);
    while (true) {
      if (!context.mounted) {
        return;
      }
      final choice = await Kdbx4UpgradeDialog.show(context);
      if (choice == null) {
        return;
      }
      final plan = await _run(
        runWithProgress,
        () => kdbxBloc.prepareKdbx4Upgrade(file),
        loc.kdbx4UpgradeLoading,
      );
      if (choice == Kdbx4UpgradeChoice.copyFirst) {
        final source = kdbxBloc.fileSourceForKdbxFile(file);
        if (source == null) {
          throw const Kdbx4UpgradeException(Kdbx4UpgradeFailure.changed);
        }
        final result = await saveCopy(
          source: source,
          bytes: plan.originalBytes,
          confirmButtonText: loc.saveButtonLabel,
        );
        if (!context.mounted) {
          return;
        }
        switch (result) {
          case SaveCopyResult.saved:
            break;
          case SaveCopyResult.canceled:
            // Never upgrade without the copy they asked for. Ask again.
            continue;
          case SaveCopyResult.sameFile:
            await showFailure(loc.kdbx4UpgradeCopySameFile);
            continue;
          case SaveCopyResult.failed:
            await showFailure(loc.kdbx4UpgradeCopyFailed);
            return;
        }
      }
      final numEntries = await _run(
        runWithProgress,
        () => kdbxBloc.upgradeToKdbx4(plan),
        loc.kdbx4UpgradeRunning,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loc.kdbx4UpgradeSuccessful(numEntries))),
        );
      }
      return;
    }
  } on Kdbx4UpgradeException catch (e) {
    if (context.mounted) {
      await showFailure(_failureMessage(loc, e.failure));
    }
  }
}

/// The error is passed around [runWithProgress], which would show its own
/// error dialog with technical details.
Future<T> _run<T>(
  RunWithProgress runWithProgress,
  Future<T> Function() task,
  String label,
) async {
  late final Future<T> Function() result;
  await runWithProgress(() async {
    try {
      final value = await task();
      result = () async => value;
    } on Kdbx4UpgradeException catch (e) {
      result = () async => throw e;
    }
  }, label);
  return result();
}

String _failureMessage(AppLocalizations loc, Kdbx4UpgradeFailure failure) =>
    switch (failure) {
      Kdbx4UpgradeFailure.readOnly => loc.kdbx4UpgradeReadOnly,
      Kdbx4UpgradeFailure.unsavedChanges => loc.kdbx4UpgradeUnsavedChanges,
      Kdbx4UpgradeFailure.duplicateEntries => loc.kdbx4UpgradeDuplicateEntries,
      Kdbx4UpgradeFailure.unavailable => loc.kdbx4UpgradeUnavailable,
      Kdbx4UpgradeFailure.alreadyUpgraded => loc.kdbx4UpgradeAlreadyUpgraded,
      Kdbx4UpgradeFailure.changed => loc.kdbx4UpgradeChanged,
      Kdbx4UpgradeFailure.checkFailed => loc.kdbx4UpgradeCheckFailed,
      Kdbx4UpgradeFailure.notSaved => loc.kdbx4UpgradeNotSaved,
    };
