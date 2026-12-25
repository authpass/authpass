import 'dart:typed_data';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/database_comparison.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/compare_databases_screen.dart';
import 'package:authpass/ui/widgets/kdbx4_upgrade_dialog.dart'
    show RunWithProgress;
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

final _logger = Logger('compare_databases');

typedef PickedFile = ({String name, Uint8List bytes});

/// Asks the user for a file. Null if that was canceled.
typedef PickFile = Future<PickedFile?> Function(BuildContext context);

/// Reads the file right away, so neither a bookmark nor a permission has to be
/// kept for it.
Future<PickedFile?> _pickFile(BuildContext context) async {
  if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
    final kdbxBloc = context.read<KdbxBloc>();
    final picked = await MobileFilePicker(context).pick(
      context,
      onDone: (info) async {
        if (AuthPassPlatform.isAndroid && info.persistable) {
          await kdbxBloc.forgetAndroidDocument(info.identifier);
        }
      },
    );
    return picked == null
        ? null
        : (
            name: picked.info.fileName ?? path.basename(picked.path),
            bytes: picked.bytes,
          );
  }
  final file = await openFile();
  return file == null
      ? null
      : (name: file.name, bytes: await file.readAsBytes());
}

/// Lets the user choose another database, and shows how it is different from
/// the open [file].
///
/// A file which is chosen only for this is not opened in the [kdbxBloc], so it
/// is neither listed nor remembered, and neither is its password.
Future<void> compareWithAnotherDatabase(
  BuildContext context, {
  required KdbxBloc kdbxBloc,
  required KdbxOpenedFile file,
  required RunWithProgress runWithProgress,
  PickFile pickFile = _pickFile,
}) async {
  final others = [
    for (final opened in kdbxBloc.openedFiles.values) ...[
      if (!identical(opened.kdbxFile, file.kdbxFile)) ...[
        opened,
      ],
    ],
  ];
  final name = file.fileSource.displayName;
  final choice = others.isEmpty
      ? const _Choice(null)
      : await _DatabaseChooser.show(context, name: name, others: others);
  if (choice == null || !context.mounted) {
    return;
  }
  ComparedDatabase? other;
  try {
    if (choice.opened case final opened?) {
      other = ComparedDatabase.open(opened);
    } else {
      final picked = await pickFile(context);
      if (picked == null || !context.mounted) {
        return;
      }
      other = await _openPicked(
        context,
        picked,
        kdbxBloc: kdbxBloc,
        file: file,
        runWithProgress: runWithProgress,
        pickFile: pickFile,
      );
    }
    if (other == null) {
      return;
    }
    if (!context.mounted) {
      other.dispose();
      return;
    }
    final comparison = DatabaseComparison.of(
      ComparedDatabase.open(file),
      other,
    );
    await Navigator.of(
      context,
    ).push(
      CompareDatabasesScreen.route(comparison, lockEpoch: kdbxBloc.lockEpoch),
    );
  } catch (e) {
    other?.dispose();
    // The message can have content of the file. The dialog has none of it
    // either, because its text can be logged or sent as an error report.
    _logger.warning('Unable to compare the databases: ${e.runtimeType}');
    if (!context.mounted) {
      return;
    }
    final loc = AppLocalizations.of(context);
    await DialogUtils.showErrorDialog(
      context,
      loc.compareDatabasesErrorTitle,
      loc.compareDatabasesErrorBody,
      routeAppend: 'compareDatabases',
    );
  }
}

/// Null if the user canceled, or the app was locked.
Future<ComparedDatabase?> _openPicked(
  BuildContext context,
  PickedFile picked, {
  required KdbxBloc kdbxBloc,
  required KdbxOpenedFile file,
  required RunWithProgress runWithProgress,
  required PickFile pickFile,
}) async {
  KdbxFile? opened;
  Object? error;
  await runWithProgress(() async {
    try {
      opened = await kdbxBloc.readForComparison(
        picked.bytes,
        open: file.kdbxFile,
      );
    } catch (e) {
      error = e;
    }
  }, AppLocalizations.of(context).compareDatabasesOpening);
  if (error case final error?) {
    if (error is! KdbxInvalidKeyException) {
      throw error;
    }
    if (!context.mounted) {
      return null;
    }
    opened = await _PasswordDialog.show(
      context,
      kdbxBloc: kdbxBloc,
      picked: picked,
      openName: file.fileSource.displayName,
      pickFile: pickFile,
    );
  }
  return switch (opened) {
    final opened? => ComparedDatabase.picked(name: picked.name, file: opened),
    null => null,
  };
}

class _Choice {
  const _Choice(this.opened);

  /// Null to choose a file.
  final KdbxOpenedFile? opened;
}

class _DatabaseChooser extends StatelessWidget {
  const _DatabaseChooser({required this.name, required this.others});

  final String name;
  final List<KdbxOpenedFile> others;

  static Future<_Choice?> show(
    BuildContext context, {
    required String name,
    required List<KdbxOpenedFile> others,
  }) => showModalBottomSheet<_Choice>(
    context: context,
    routeSettings: const RouteSettings(name: '/compareDatabases/chooser'),
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _DatabaseChooser(name: name, others: others),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                loc.compareDatabasesChoose(name),
                style: theme.textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Semantics(
                header: true,
                child: Text(
                  loc.compareDatabasesOpenFiles,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            for (final other in others) ...[
              ListTile(
                leading: other.fileSource.displayIcon.iconData.widget(
                  color: other.openedFile.color,
                ),
                title: Text(other.fileSource.displayName),
                subtitle: Text(
                  other.fileSource.displayPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(context).pop(_Choice(other)),
              ),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: Text(loc.compareDatabasesChooseFile),
              subtitle: Text(loc.compareDatabasesChooseFileSubtitle),
              onTap: () => Navigator.of(context).pop(const _Choice(null)),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

typedef _ReadResult = ({KdbxFile? file, Object? error});

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.kdbxBloc,
    required this.picked,
    required this.openName,
    required this.pickFile,
  });

  final KdbxBloc kdbxBloc;
  final PickedFile picked;
  final String openName;
  final PickFile pickFile;

  /// Returns the decrypted file. Null if the user canceled. Throws if it cannot
  /// be read for another reason than a wrong password.
  static Future<KdbxFile?> show(
    BuildContext context, {
    required KdbxBloc kdbxBloc,
    required PickedFile picked,
    required String openName,
    required PickFile pickFile,
  }) async {
    final result = await showDialog<_ReadResult>(
      context: context,
      routeSettings: const RouteSettings(
        name: '/dialog/compareDatabases/password',
      ),
      barrierDismissible: false,
      builder: (context) => _PasswordDialog(
        kdbxBloc: kdbxBloc,
        picked: picked,
        openName: openName,
        pickFile: pickFile,
      ),
    );
    if (result?.error case final error?) {
      throw error;
    }
    return result?.file;
  }

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  String? _invalidPassword;
  PickedFile? _keyFile;
  AndroidCredentialLock? _lock;

  /// Counts up with every attempt and lock. Only the latest attempt counts.
  int _attempt = 0;
  bool _isReading = false;

  @override
  void initState() {
    super.initState();
    _lock = context.read<AndroidCredentialLock?>()?..addListener(_reset);
  }

  @override
  void dispose() {
    _lock?.removeListener(_reset);
    _controller.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _attempt++;
      _isReading = false;
      _invalidPassword = null;
      _keyFile = null;
      _controller.clear();
    });
  }

  Future<void> _chooseKeyFile() async {
    final PickedFile? keyFile;
    try {
      keyFile = await widget.pickFile(context);
    } catch (e) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop<_ReadResult>((file: null, error: e));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _keyFile = keyFile;
      // The same password can be right with another key file.
      _invalidPassword = null;
    });
  }

  Future<void> _read() async {
    if (_isReading) {
      return;
    }
    final attempt = ++_attempt;
    final password = _controller.text;
    setState(() {
      _isReading = true;
      _invalidPassword = null;
    });
    KdbxFile? file;
    Object? error;
    try {
      file = await widget.kdbxBloc.readForComparisonWithPassword(
        widget.picked.bytes,
        password: password,
        keyFile: _keyFile?.bytes,
      );
    } catch (e) {
      error = e;
    }
    if (!mounted || attempt != _attempt) {
      file?.dispose();
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) {
      file?.dispose();
      setState(() => _isReading = false);
      return;
    }
    if (error is! KdbxInvalidKeyException) {
      Navigator.of(context).pop<_ReadResult>((file: file, error: error));
      return;
    }
    setState(() {
      _isReading = false;
      _invalidPassword = password;
    });
    _formKey.currentState?.validate();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.compareDatabasesPasswordTitle(widget.picked.name)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(loc.compareDatabasesPasswordBody(widget.openName)),
              const SizedBox(height: 16),
              PasswordInputField(
                controller: _controller,
                labelText: loc.masterPasswordInputLabel,
                validator: invalidPasswordValidator(
                  invalidValue: () => _invalidPassword,
                  message: loc.masterPasswordIncorrectValidator,
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onEditingComplete: _read,
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.key),
                label: Text(_keyFile?.name ?? loc.useKeyFile),
                onPressed: _isReading ? null : _chooseKeyFile,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: _isReading ? null : _read,
          child: _isReading
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(loc.compareDatabasesCompare),
        ),
      ],
    );
  }
}
