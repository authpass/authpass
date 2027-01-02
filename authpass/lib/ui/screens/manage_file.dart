import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/autofill/windows_passkeys.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/screens/import_comparison_screen.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/vault/export_page.dart';
import 'package:authpass/ui/screens/vault/master_password_check.dart';
import 'package:authpass/ui/screens/vault/name_and_color.dart';
import 'package:authpass/ui/screens/vault/protection_page.dart';
import 'package:authpass/ui/screens/vault/vault_format.dart';
import 'package:authpass/ui/screens/vault/vault_passwords.dart';
import 'package:authpass/ui/screens/vault/vault_summary.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/ui/widgets/compare_databases.dart';
import 'package:authpass/ui/widgets/kdbx4_upgrade_dialog.dart';
import 'package:authpass/ui/widgets/offline_copy.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/logging_utils.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:collection/collection.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('manage_file');

/// The page about a vault: how safe it is, what is in it, and everything which
/// changes the vault as a whole.
class ManageFileScreen extends StatefulWidget {
  const ManageFileScreen({
    super.key,
    required this.fileSource,
    this.navigation,
    this.onLeave,
  });

  final FileSource fileSource;

  /// Remembers which part is open, if this is in the settings of the main
  /// screen.
  final AppNavigation? navigation;

  /// Goes back within the settings, instead of leaving the route.
  final VoidCallback? onLeave;

  static Route<void> route(FileSource fileSource) => MaterialPageRoute(
    settings: const RouteSettings(name: '/manageFile'),
    builder: (context) => ManageFileScreen(
      fileSource: fileSource,
    ),
  );

  @override
  _ManageFileScreenState createState() => _ManageFileScreenState();
}

class _ManageFileScreenState extends State<ManageFileScreen>
    with StreamSubscriberMixin {
  FileSource? _currentFileSource;

  /// Stays the same after the vault was saved somewhere else.
  KdbxFile? _kdbxFile;
  VaultPage _ownPage = VaultPage.overview;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_currentFileSource == null) {
      _init();
    }
  }

  void _init() {
    // when changing the database name, we have to refresh the file source.
    final kdbxBloc = Provider.of<KdbxBloc>(context);
    _currentFileSource = widget.fileSource;
    _kdbxFile = kdbxBloc.fileForFileSource(widget.fileSource)?.kdbxFile;
    handleSubscription(
      kdbxBloc.openedFilesChanged.listen((event) {
        setState(() {
          final vault = event.values.firstWhereOrNull(
            (vault) => identical(vault.kdbxFile, _kdbxFile),
          );
          if (vault != null) {
            _currentFileSource = vault.fileSource;
          }
        });
      }),
    );
  }

  void _show(VaultPage page) {
    if (widget.navigation case final navigation?) {
      navigation.showVaultPage(page);
    } else {
      setState(() => _ownPage = page);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.navigation]),
    builder: (context, _) {
      final loc = AppLocalizations.of(context);
      final fileSource = _currentFileSource!;
      final vault = context.read<KdbxBloc>().fileForFileSource(fileSource);
      final page = widget.navigation?.vaultPage ?? _ownPage;
      final isPart = page != VaultPage.overview;
      final onBack = isPart ? () => _show(VaultPage.overview) : widget.onLeave;
      return BackStep(
        enabled: onBack != null,
        onBack: () => onBack?.call(),
        child: Scaffold(
          appBar: AppBar(
            leading: onBack == null ? null : BackButton(onPressed: onBack),
            title: isPart
                ? Text(_title(loc, page))
                : Row(
                    children: [
                      if (vault != null) ...[
                        VaultMark(vault: vault),
                        const SizedBox(width: 8),
                      ],
                      Flexible(child: Text(fileSource.displayName)),
                    ],
                  ),
          ),
          body: vault == null ? null : _part(page, fileSource, vault.kdbxFile),
        ),
      );
    },
  );

  static String _title(AppLocalizations loc, VaultPage page) => switch (page) {
    VaultPage.overview => loc.vaultSectionManage,
    VaultPage.shared => loc.vaultShared,
    VaultPage.easy => loc.vaultEasy,
    VaultPage.protection => loc.vaultProtection,
    VaultPage.format => loc.vaultFormat,
    VaultPage.export => loc.vaultExport,
  };

  Widget _part(VaultPage page, FileSource fileSource, KdbxFile file) =>
      switch (page) {
        VaultPage.overview => ManageFile(
          fileSource: fileSource,
          onShow: _show,
          onHistory: widget.navigation?.showHistory,
          onClosed: _closed,
          onFileSourceChanged: (fileSource) {
            // The user can leave while the database is being saved.
            if (!mounted) {
              return;
            }
            widget.navigation?.vaultMoved(fileSource);
            setState(() {
              _currentFileSource = fileSource;
            });
          },
        ),
        VaultPage.shared || VaultPage.easy => VaultPasswordList(
          key: PageStorageKey(page.name),
          file: file,
          shared: page == VaultPage.shared,
        ),
        VaultPage.protection => _VaultScrollView(
          name: page.name,
          child: ProtectionPage(file: file, fileSource: fileSource),
        ),
        VaultPage.format => _VaultScrollView(
          name: page.name,
          child: VaultFormat(file: file),
        ),
        VaultPage.export => _VaultScrollView(
          name: page.name,
          child: ExportPage(
            file: file,
            fileSource: fileSource,
            onDone: () => _show(VaultPage.overview),
          ),
        ),
      };

  void _closed() {
    if (widget.onLeave case final onLeave?) {
      onLeave();
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }
}

/// One part of the page, which goes on where it was after a visit to another.
class _VaultScrollView extends StatelessWidget {
  _VaultScrollView({required String name, required this.child})
    : super(key: PageStorageKey(name));

  final Widget child;

  @override
  Widget build(BuildContext context) => AuthPassScrollbar(
    builder: (context, controller) => SingleChildScrollView(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 24),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxTextWidth,
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// The first part, with everything which leads to the others.
class ManageFile extends StatefulWidget {
  const ManageFile({
    super.key,
    required this.fileSource,
    required this.onFileSourceChanged,
    this.onShow,
    this.onHistory,
    this.onClosed,
  });

  final FileSource fileSource;
  final void Function(FileSource newFileSource) onFileSourceChanged;

  /// Leads to what happened in the vault, if that is possible from here.
  final ValueChanged<FileSource>? onHistory;

  /// Leads to another part of the page.
  final ValueChanged<VaultPage>? onShow;

  /// Called after the vault was closed here.
  final VoidCallback? onClosed;

  @override
  _ManageFileState createState() => _ManageFileState();
}

class _ManageFileState extends State<ManageFile> with FutureTaskStateMixin {
  late KdbxBloc _kdbxBloc;
  KdbxOpenedFile? _file;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_file == null) {
      _init();
    }
  }

  @override
  void didUpdateWidget(ManageFile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fileSource != widget.fileSource) {
      _init();
    }
  }

  void _init() {
    _logger.fine('Updating widget. _init()');
    _kdbxBloc = Provider.of<KdbxBloc>(context);
    _file = _kdbxBloc.fileForFileSource(widget.fileSource);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final env = Provider.of<Env>(context);
    // Where the system asks AuthPass. Chrome asks the running app instead.
    final system =
        AuthPassPlatform.isIOS ||
        _kdbxBloc.macAutofill != null ||
        AndroidPopupSession.isLauncher;
    final chrome = BrowserSettings.available(context);
    final windows = context.watch<WindowsPasskeys?>()?.isAvailable ?? false;
    final file = _file!.kdbxFile;
    return ProgressOverlay(
      task: task,
      child: _VaultScrollView(
        name: VaultPage.overview.name,
        child: VaultPasswordsBuilder(
          file: file,
          builder: (context, passwords) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                VaultSummary(
                  file: file,
                  passwords: passwords,
                  canProtect: _file!.fileSource.supportsWrite,
                  onCheckPassword: _checkPassword,
                  onChangePassword: _changePassword,
                  onShow: _show,
                ),
                VaultSection(
                  title: loc.vaultSectionFile,
                  children: [
                    _masterPassword(loc, file),
                    _protection(loc, file),
                  ],
                ),
                VaultSection(
                  title: loc.vaultSectionPasswords,
                  note: loc.vaultCheckedHere,
                  children: _passwords(loc, passwords),
                ),
                VaultSection(
                  title: loc.vaultSectionLoss,
                  note: loc.vaultCopyNote,
                  children: [
                    if (widget.onHistory case final onHistory?) ...[
                      ListTile(
                        leading: const Icon(AppIcons.history),
                        title: Text(loc.historyTitle),
                        subtitle: Text(loc.historyHint),
                        onTap: () => onHistory(_file!.fileSource),
                      ),
                    ],
                    ListTile(
                      leading: const Icon(AppIcons.download),
                      title: Text(loc.vaultCopy),
                      subtitle: Text(loc.vaultCopyHint),
                      onTap: task == null ? _saveCopy : null,
                    ),
                  ],
                ),
                VaultSection(
                  title: loc.vaultSectionContents,
                  children: [
                    VaultStatistics(contents: VaultContents.of(file)),
                  ],
                ),
                VaultSection(
                  title: loc.vaultSectionManage,
                  children: [
                    ListTile(
                      leading: const Icon(AppIcons.key),
                      title: Text(loc.changeMasterPasswordActionLabel),
                      onTap: _changePassword,
                    ),
                    ListTile(
                      leading: _file!.fileSource.displayIcon.iconData.widget(),
                      title: Text(loc.vaultLocation),
                      subtitle: _FileLocation(
                        key: ValueKey(_file!.fileSource.uuid),
                        fileSource: _file!.fileSource,
                      ),
                      trailing: SaveFileAsDialogButton(
                        file: _file!,
                        onSave: (fileSave) {
                          asyncRunTask((progress) async {
                            final f = await fileSave;
                            widget.onFileSourceChanged(f.fileSource);
                          }, label: loc.saving);
                        },
                        includeLocal: true,
                      ),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.refresh),
                      title: Text(loc.databaseReload),
                      onTap: _reloadCallback(loc),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.edit),
                      title: Text(loc.vaultNameAndColor),
                      subtitle: Text(
                        file.body.meta.databaseName.get() ?? nonNls(''),
                      ),
                      trailing: VaultMark(vault: _file!),
                      onTap: task == null ? _changeNameAndColor : null,
                    ),
                    if (system || chrome || windows) ...[
                      // The AutoFill page has the same switch.
                      StreamBuilder<void>(
                        stream: _kdbxBloc.openedFilesChanged,
                        builder: (context, _) => _autofillSwitch(
                          system: system,
                          chrome: chrome,
                          windows: windows,
                        ),
                      ),
                    ],
                    ListTile(
                      leading: const Icon(AppIcons.compare),
                      title: Text(loc.compareDatabasesAction),
                      subtitle: Text(loc.compareDatabasesActionSubtitle),
                      onTap: task == null ? _compare : null,
                    ),
                    if (_file!.fileSource.supportsWrite) ...[
                      ListTile(
                        leading: const Icon(AppIcons.import),
                        title: Text(loc.importPasswordsAction),
                        subtitle: Text(loc.importPasswordsCompareHint),
                        onTap: task == null
                            ? () => importIntoOpenVault(context, _file!)
                            : null,
                      ),
                    ],
                    if (file.header.version < KdbxVersion.V4) ...[
                      ListTile(
                        leading: const Icon(AppIcons.upgrade),
                        title: Text(
                          loc.databaseKdbxUpgradeVersion(KdbxVersion.V4),
                        ),
                        subtitle: Text(loc.vaultUpgradeHint),
                        onTap: task == null ? _upgradeToKdbx4 : null,
                      ),
                    ],
                    ListTile(
                      leading: const Icon(AppIcons.info),
                      title: Text(loc.vaultFormat),
                      subtitle: Text(VaultFormat.summary(file)),
                      onTap: () => _show(VaultPage.format),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.export),
                      title: Text(loc.vaultExport),
                      subtitle: Text(loc.vaultExportHint),
                      onTap: () => _show(VaultPage.export),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.lock),
                      title: Text(loc.closeAndLockFile),
                      onTap: task == null ? _close : null,
                    ),
                    if (env.isDebug) ...[
                      ListTile(
                        leading: const Icon(AppIcons.bug),
                        title: Text(
                          nonNls(
                            'DEBUG: Copy XML (${file.dirtyObjects.length} dirty)',
                          ),
                        ),
                        onTap: () => copySecret(
                          file.body.toXml().toXmlString(pretty: true),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _show(VaultPage page) => widget.onShow?.call(page);

  Widget _masterPassword(AppLocalizations loc, KdbxFile file) {
    final rating = MasterPasswordRating.of(file);
    final withoutPassword = MasterPasswordRating.isWithoutPassword(file);
    return VaultStatusTile(
      icon: AppIcons.key,
      title: loc.vaultMasterPassword,
      subtitle: withoutPassword
          ? loc.vaultMasterPasswordNone
          : rating == null
          ? loc.vaultMasterPasswordHint
          : passwordReasons(loc, rating),
      status: switch (rating?.strength) {
        null => VaultStatus.unknown,
        PasswordStrength.weak || PasswordStrength.fair => VaultStatus.better,
        PasswordStrength.good || PasswordStrength.strong => VaultStatus.good,
      },
      word: withoutPassword
          ? loc.vaultStatusNone
          : rating == null
          ? loc.vaultStatusUnknown
          : passwordStrengthName(loc, rating.strength),
      onTap: withoutPassword
          ? null
          : rating == null
          ? _checkPassword
          : _changePassword,
    );
  }

  Widget _protection(AppLocalizations loc, KdbxFile file) {
    final protection = VaultProtection.of(file);
    final isEnough = protection?.isEnough ?? false;
    return VaultStatusTile(
      icon: AppIcons.time,
      title: loc.vaultProtection,
      subtitle: isEnough
          ? loc.vaultProtectionGood
          : protection == null
          ? loc.vaultProtectionOld
          : loc.vaultProtectionLow,
      status: isEnough ? VaultStatus.good : VaultStatus.better,
      word: isEnough ? loc.vaultStatusGood : loc.vaultStatusBetter,
      onTap: () => _show(VaultPage.protection),
    );
  }

  List<Widget> _passwords(AppLocalizations loc, VaultPasswords? passwords) {
    if (passwords == null) {
      return [
        ListTile(
          leading: const Icon(AppIcons.security),
          title: Text(loc.vaultChecking),
        ),
      ];
    }
    final shared = passwords.shared;
    final easy = passwords.easy;
    return [
      VaultStatusTile(
        icon: AppIcons.copy,
        title: loc.vaultShared,
        subtitle: shared.isEmpty
            ? loc.vaultSharedNone
            : loc.vaultSharedCount(shared.length, passwords.sharedCount),
        status: shared.isEmpty ? VaultStatus.good : VaultStatus.better,
        word: shared.isEmpty
            ? loc.vaultStatusNone
            : '${passwords.sharedCount}', // NON-NLS
        onTap: shared.isEmpty ? null : () => _show(VaultPage.shared),
      ),
      VaultStatusTile(
        icon: AppIcons.weakPassword,
        title: loc.vaultEasy,
        subtitle: easy.isEmpty
            ? loc.vaultEasyNone
            : loc.vaultEasyExample(
                easy.length,
                easy.first.label?.nullIfBlank() ?? loc.noTitle,
              ),
        status: easy.isEmpty ? VaultStatus.good : VaultStatus.better,
        word: easy.isEmpty ? loc.vaultStatusNone : '${easy.length}', // NON-NLS
        onTap: easy.isEmpty ? null : () => _show(VaultPage.easy),
      ),
    ];
  }

  Future<void> _checkPassword() async {
    await checkMasterPassword(context, _file!.kdbxFile);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _changePassword() async {
    await Navigator.of(context, rootNavigator: true).push(
      MasterPasswordChangeScreen.route(fileSource: widget.fileSource),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _changeNameAndColor() async {
    final loc = AppLocalizations.of(context);
    final databaseName = _file!.kdbxFile.body.meta.databaseName;
    final (name, color) =
        await showNameAndColor(
          context,
          name: databaseName.get() ?? nonNls(''),
          color: _file!.openedFile.color,
        ) ??
        (null, null);
    if (name == null || !mounted) {
      return;
    }
    if (color != _file!.openedFile.color) {
      _file = await _kdbxBloc.updateOpenedFile(
        _file!,
        (b) => b.colorCode = color?.toARGB32(),
      );
      if (!mounted) {
        return;
      }
      setState(() {});
    }
    if (name == databaseName.get()) {
      return;
    }
    databaseName.set(name);
    await asyncRunTask((progress) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        _file = await _kdbxBloc.saveAs(
          _file!,
          _file!.fileSource.copyWithDatabaseName(name),
        );
      } on StorageUnreachableException catch (e) {
        if (!mounted) {
          rethrow;
        }
        await DialogUtils.showSaveError(
          context,
          e,
          change: UnsavedChange.kept,
        );
      }
    }, label: loc.saving);
  }

  Future<void> _saveCopy() async {
    await asyncRunTask(
      (progress) => saveVaultCopy(context, _file!),
      label: AppLocalizations.of(context).saving,
    );
  }

  Future<void> _close() async {
    if (!await confirmLeavingEdit(context) || !mounted) {
      return;
    }
    // The page can go away together with the vault.
    final navigator = Navigator.of(context, rootNavigator: true);
    final onClosed = widget.onClosed;
    await _kdbxBloc.close(_file!.kdbxFile);
    if (_kdbxBloc.openedFilesKdbx.isNotEmpty) {
      onClosed?.call();
    } else if (navigator.mounted) {
      // There is nothing to show in the main screen.
      unawaited(
        navigator.pushAndRemoveUntil(LockedScreen.route(), (_) => false),
      );
    }
  }

  VoidCallback? _reloadCallback(AppLocalizations loc) =>
      asyncTaskCallback((progress) async {
        final appender = MemoryAppender()..attachToLogger(Logger.root);
        var lastStatus = ReloadStatus.error;
        OfflineReason? problem;
        try {
          await for (final status in _kdbxBloc.reload(_file!)) {
            lastStatus = status;
            progress.progressLabel = loc.progressStatus(status);
          }
        } catch (e, stackTrace) {
          lastStatus = ReloadStatus.error;
          problem = OfflineReason.of(e);
          if (problem == null) {
            _logger.severe('Error during merge.', e, stackTrace);
          } else {
            await _kdbxBloc.addOfflineCopy(_file!.fileSource, problem);
          }
        } finally {
          // make sure logs are processed
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await appender.dispose();
          if (mounted) {
            if (problem != null) {
              await _explainOffline(problem);
            } else {
              await LogViewerDialog(
                title: loc.finishedMerge(lastStatus),
                log: appender.log,
              ).open(context);
            }
          }
        }
      });

  /// Tells why the current version couldn't be loaded, and asks for what is
  /// missing.
  Future<void> _explainOffline(OfflineReason problem) async {
    final loc = AppLocalizations.of(context);
    final source = _file!.fileSource;
    if (source is! FileSourceCloudStorage) {
      return;
    }
    final storage = source.storageNameOnScreen(loc);
    switch (problem) {
      case OfflineReason.noConnection:
        await DialogUtils.showNoConnection(
          context,
          loc.noConnectionText(storage),
        );
      case OfflineReason.serverTrouble:
        await DialogUtils.showSimpleAlertDialog(
          context,
          null,
          [
            loc.offlineServerTrouble(storage),
            loc.offlineTriesAgain,
          ].join(Nls.SP),
          routeAppend: 'serverTrouble',
        );
      case OfflineReason.noAccess:
        final provider = source.provider;
        final hasAccess = provider is CloudStorageFileChooser
            ? await CloudStorageAuthentication.regainAccessTo(context, source)
            : await CloudStorageAuthentication.signIn(context, provider);
        if (hasAccess && mounted) {
          await loadOfflineCopies(context, regained: provider);
        }
      case OfflineReason.otherAccount:
        if (await CloudOtherAccountScreen.signIn(context, source) && mounted) {
          await loadOfflineCopies(context, regained: source.provider);
        }
      case OfflineReason.moved:
        // The notice says it if the vault isn't there.
        await loadOfflineCopies(context, regained: source.provider);
      case OfflineReason.notLoaded:
        throw StateError('$problem comes from no error.');
    }
  }

  Future<void> _compare() => compareWithAnotherDatabase(
    context,
    kdbxBloc: _kdbxBloc,
    file: _file!,
    runWithProgress: (task, label) =>
        asyncRunTask((progress) => task(), label: label),
  );

  Widget _autofillSwitch({
    required bool system,
    required bool chrome,
    required bool windows,
  }) {
    final loc = AppLocalizations.of(context);
    final file = _kdbxBloc.fileForFileSource(widget.fileSource) ?? _file!;
    final enabled = file.openedFile.autofillEnabledOrDefault;
    final android = AndroidPopupSession.isLauncher;
    // kdbx3 keeps no transformed key, so the autofill mirror has nothing to
    // cache and the extension could never open the copy. See [AutofillMirror].
    final outdated =
        system && !android && file.kdbxFile.header.version < KdbxVersion.V4;
    final canAutofill = chrome || !outdated;
    return SwitchListTile(
      secondary: const Icon(AppIcons.autofill),
      title: Text(loc.databaseAutofill),
      // Said outright for kdbx3, rather than leaving a switch that is on and
      // quietly offers nothing.
      subtitle: Text(
        android
            ? loc.androidAutofillVault
            : windows && !chrome
            ? loc.windowsPasskeysVault
            : !system
            ? loc.databaseAutofillChrome
            : outdated
            ? chrome
                  ? loc.databaseAutofillOnlyChrome
                  : loc.databaseAutofillNeedsKdbx4
            : [
                enabled
                    ? loc.databaseAutofillCopyWarning
                    : loc.databaseAutofillSubtitle,
                if (chrome) ...[
                  loc.databaseAutofillAlsoChrome,
                ],
              ].join('\n'), // NON-NLS
      ),
      value: canAutofill && enabled,
      onChanged: !canAutofill
          ? (task == null ? (_) => _upgradeToKdbx4() : null)
          : (enabled) => unawaited(_setAutofill(file, enabled)),
    );
  }

  Future<void> _setAutofill(KdbxOpenedFile file, bool enabled) async {
    try {
      _file = await _kdbxBloc.updateOpenedFile(
        file,
        (b) => b.autofillEnabled = enabled,
      );
    } on AutofillRevocationException catch (e) {
      if (mounted) {
        await DialogUtils.showAutofillRevocationError(context, e);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {});
    if (enabled && AuthPassPlatform.isIOS) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).databaseAutofillSystemHint,
          ),
        ),
      );
    }
  }

  Future<void> _upgradeToKdbx4() async {
    await offerKdbx4Upgrade(
      context,
      kdbxBloc: _kdbxBloc,
      file: _file!.kdbxFile,
      runWithProgress: (task, label) =>
          asyncRunTask((progress) => task(), label: label),
    );
    if (mounted) {
      setState(() {
        _file = _kdbxBloc.fileForFileSource(widget.fileSource) ?? _file;
      });
    }
  }
}

/// Path, storage and, as soon as it is known, the account of a file.
class _FileLocation extends StatefulWidget {
  const _FileLocation({super.key, required this.fileSource});

  final FileSource fileSource;

  @override
  _FileLocationState createState() => _FileLocationState();
}

class _FileLocationState extends State<_FileLocation> {
  late final Future<String?> _account = widget.fileSource.loadStorageAccount();

  @override
  void initState() {
    super.initState();
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    // For the name of the account.
    context.watch<CloudStorageBloc>();
    final storageName = widget.fileSource.storageNameOnScreen(loc);
    return FutureBuilder<String?>(
      future: _account,
      builder: (context, snapshot) {
        final account = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.fileSource.displayPath),
            if (storageName != null) ...[
              Text(storageName),
            ],
            if (widget.fileSource.saveNotice(loc) case final notice?) ...[
              Text(notice),
            ],
            if (account != null && account.isNotEmpty) ...[
              Text(loc.databaseStorageAccount(account)),
            ],
          ],
        );
      },
    );
  }
}
