import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/export/csv_export.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/pick_file.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/ui/widgets/savefile/save_csv_export.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('export_page');

/// Saves the entries of a vault as a file which is not encrypted, after saying
/// so and asking for the master password again.
class ExportPage extends StatefulWidget {
  const ExportPage({
    super.key,
    required this.file,
    required this.fileSource,
    required this.onDone,
  });

  final KdbxFile file;
  final FileSource fileSource;

  /// Called after the file was saved.
  final VoidCallback onDone;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  final _password = TextEditingController();
  final _focusNode = FocusNode();
  PickedFile? _keyFile;
  String? _error;
  bool _isRunning = false;

  /// Syncing can change this while the page is open.
  bool get _hasEntries => const AllEntries().entries([widget.file]).isNotEmpty;

  /// Whether AuthPass has the key file, or knows that there is none. After
  /// Quick Unlock, it only has a hash of the password and the key file.
  bool get _knowsKeyFile => widget.file.credentials is KeyFileComposite;

  /// Then the key file is all there is to ask for.
  bool get _isWithoutPassword =>
      MasterPasswordRating.isWithoutPassword(widget.file);

  @override
  void dispose() {
    _password.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _isConfirmed(KdbxBloc kdbxBloc) => _knowsKeyFile && !_isWithoutPassword
      ? MasterPasswordRating.matches(widget.file, _password.text)
      : kdbxBloc.verifyForResume(
          widget.file,
          _password.text,
          _keyFile?.bytes,
        );

  Future<void> _export() async {
    if (_isRunning || !_hasEntries) {
      return;
    }
    final loc = AppLocalizations.of(context);
    final kdbxBloc = context.read<KdbxBloc>();
    if (!_isConfirmed(kdbxBloc)) {
      setState(() {
        _error = _isWithoutPassword
            ? loc.vaultExportWrongKeyFile
            : _knowsKeyFile
            ? loc.vaultCheckWrong
            : loc.vaultExportWrong;
      });
      if (!_isWithoutPassword) {
        _focusNode.requestFocus();
      }
      return;
    }
    setState(() {
      _error = null;
      _isRunning = true;
    });
    if (!_isWithoutPassword) {
      unawaited(MasterPasswordRating.rate(widget.file, _password.text));
      unawaited(kdbxBloc.masterPasswordTyped(widget.fileSource));
    }
    // Whoever comes next has to know them, also if nothing was saved.
    _password.clear();
    _keyFile = null;
    try {
      await _save(loc, kdbxBloc);
    } catch (error) {
      // Without details, which can have a value.
      _logger.severe('Unable to export. ${error.runtimeType}');
      if (mounted) {
        setState(() => _error = loc.vaultExportFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _isRunning = false);
      }
    }
  }

  Future<void> _save(AppLocalizations loc, KdbxBloc kdbxBloc) async {
    final export = CsvExport.of(widget.file);
    if (export.leftOut.isNotEmpty && !await _confirmLeftOut(loc, export)) {
      return;
    }
    // The vault can have been locked in the meantime.
    if (!mounted) {
      return;
    }
    // If the vault is locked while the system asks for the place, this page is
    // gone, but there is a file which somebody has to know about.
    final navigator = Navigator.of(context, rootNavigator: true);
    final (:result, :name) = await CsvExportFile.save(
      kdbxBloc: kdbxBloc,
      source: widget.fileSource,
      bytes: export.bytes,
      confirmButtonText: loc.vaultExportAction,
    );
    if (!navigator.mounted) {
      return;
    }
    switch (result) {
      case SaveCopyResult.canceled:
        return;
      case SaveCopyResult.failed:
        await _showError(navigator, loc, kdbxBloc, loc.vaultExportFailed);
      case SaveCopyResult.sameFile:
        await _showError(navigator, loc, kdbxBloc, loc.vaultCopySame);
      case SaveCopyResult.saved:
        await _tell(
          navigator,
          title: loc.vaultExportDoneTitle,
          text: loc.vaultExportDoneBody(export.count, name),
          routeName: '/dialog/alert/vaultExportDone', // NON-NLS
        );
        if (mounted) {
          widget.onDone();
        }
    }
  }

  Future<void> _showError(
    NavigatorState navigator,
    AppLocalizations loc,
    KdbxBloc kdbxBloc,
    String error,
  ) async {
    // After locking, the page is still there until the next frame.
    if (mounted && kdbxBloc.openedFilesKdbx.contains(widget.file)) {
      setState(() => _error = error);
      return;
    }
    await _tell(
      navigator,
      title: loc.vaultExport,
      text: error,
      routeName: '/dialog/alert/vaultExportFailed', // NON-NLS
    );
  }

  /// Locking removes everything from the [navigator], and the lock screen can
  /// do that once more when it opens the list of vaults. Nobody has to have
  /// seen the dialog by then, so it comes back until somebody closes it.
  static Future<void> _tell(
    NavigatorState navigator, {
    required String title,
    required String text,
    @NonNls required String routeName,
  }) async {
    var isClosed = false;
    while (!isClosed && navigator.mounted) {
      await showDialog<void>(
        context: navigator.context,
        barrierDismissible: false,
        routeSettings: RouteSettings(name: routeName),
        builder: (context) => PopScope<void>(
          // Not called if the dialog is only removed.
          onPopInvokedWithResult: (didPop, _) => isClosed = didPop,
          child: AlertDialog(
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(MaterialLocalizations.of(context).okButtonLabel),
              ),
            ],
          ),
        ),
      );
    }
  }

  Future<bool> _confirmLeftOut(AppLocalizations loc, CsvExport export) async {
    final title = loc.vaultExportLeftOutTitle(export.leftOut.length);
    final content = loc.vaultExportLeftOutBody(
      [
        for (final title in export.leftOut) ...[
          title?.nullIfBlank() ?? loc.noTitle,
        ],
      ].join(', '), // NON-NLS
    );
    if (export.count == 0) {
      // There are no others.
      await DialogUtils.showSimpleAlertDialog(
        context,
        title,
        content,
        routeAppend: 'vaultExportLeftOut',
      );
      return false;
    }
    return await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: title,
        content: content,
        positiveButtonText: loc.vaultExportLeftOutAction,
      ),
    );
  }

  Future<void> _pickKeyFile() async {
    try {
      final picked = await pickFileOnce(context);
      if (picked != null && mounted) {
        setState(() {
          _keyFile = picked;
          _error = null;
        });
      }
    } catch (error) {
      // The message can have the place of the file.
      _logger.warning('Unable to read a key file. ${error.runtimeType}');
      if (mounted) {
        setState(() {
          _error = AppLocalizations.of(context).importPasswordsErrorRead;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final error = _error;
    const gap = SizedBox(height: 16);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(loc.vaultExportIntro, style: theme.textTheme.bodyLarge),
          gap,
          _Point(
            icon: AppIcons.unprotect,
            text: loc.vaultExportUnencrypted,
            color: theme.colorScheme.error,
          ),
          gap,
          _Point(icon: AppIcons.info, text: loc.vaultExportNotInFile),
          gap,
          _Point(icon: AppIcons.warning, text: loc.vaultExportSpreadsheet),
          const SizedBox(height: 24),
          if (!_hasEntries) ...[
            Text(loc.vaultExportEmpty),
          ] else ...[
            if (!_isWithoutPassword) ...[
              Text(loc.vaultExportConfirm),
              const SizedBox(height: 8),
              PasswordInputField(
                labelText: loc.inputMasterPasswordText,
                controller: _password,
                focusNode: _focusNode,
                // The warnings come first, and a keyboard would hide them.
                autofocus: false,
                onChanged: (_) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
                onFieldSubmitted: (_) => _export(),
              ),
            ],
            if (!_knowsKeyFile || _isWithoutPassword) ...[
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(AppIcons.file),
                title: Text(loc.keyFileLabel),
                subtitle: Text(_keyFile?.name ?? loc.keyFileNone),
                trailing: _keyFile == null
                    ? null
                    : IconButton(
                        icon: const Icon(AppIcons.close),
                        tooltip: loc.keyFileRemove,
                        onPressed: () => setState(() => _keyFile = null),
                      ),
                onTap: _isRunning ? null : _pickKeyFile,
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
            gap,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: PrimaryButton(
                large: false,
                onPressed: _isRunning ? null : _export,
                child: Text(loc.vaultExportAction),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      Icon(
        icon,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      Expanded(
        child: Text(text, style: TextStyle(color: color)),
      ),
    ],
  );
}
