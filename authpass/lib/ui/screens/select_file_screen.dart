// FIXME need to fix this lint
// ignore_for_file: use_build_context_synchronously

import 'dart:async';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/cloud/cloud_link_screen.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/practise_screen.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/quick_unlock_offer.dart';
import 'package:authpass/ui/widgets/key_shape.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/savefile/download_vault.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.select_file_screen');

/// Shows [list] instead of the chooser of [context]. A page which Android or a
/// link asked for meanwhile stays on top.
@visibleForTesting
void showInsteadOfChooser(BuildContext context, Route<void> list) {
  final navigator = Navigator.of(context);
  final chooser = ModalRoute.of(context);
  if (chooser != null &&
      ((PreferencesScreen.fromSystem?.isActive ?? false) ||
          (CloudLinkScreen.last?.isActive ?? false))) {
    navigator.replace<void>(oldRoute: chooser, newRoute: list);
    return;
  }
  unawaited(navigator.pushReplacement(list));
}

class SelectFileScreen extends StatelessWidget {
  const SelectFileScreen({super.key, this.skipQuickUnlock = false});

  static const routeName = '/selectFile'; // NON-NLS

  static Route<Object> route({bool skipQuickUnlock = false}) =>
      MaterialPageRoute(
        settings: const RouteSettings(name: routeName),
        builder: (context) => SelectFileScreen(
          skipQuickUnlock: skipQuickUnlock,
        ),
      );

  static Future<void> navigate(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).pushAndRemoveUntil(SelectFileScreen.route(), (_) => false);

  /// Leaves the vault which is about to be opened, for another one.
  static void navigateBack(BuildContext context) {
    final navigator = Navigator.of(context);
    final from = ModalRoute.of(context);
    Route<dynamic>? landed;
    navigator.popUntil((route) {
      landed = route;
      // The first start has no list of vaults yet. The tour, which is the same
      // page on top of that list, is left as well.
      return route.isFirst || route.settings.name == routeName;
    });
    if (landed == from) {
      navigator.pushReplacement(SelectFileScreen.route(skipQuickUnlock: true));
    } else if (landed?.settings.name != routeName &&
        landed?.settings.name != OnboardingScreen.routeName) {
      navigator.push(SelectFileScreen.route(skipQuickUnlock: true));
    }
  }

  final bool skipQuickUnlock;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SelectFileWidget(
      skipQuickUnlock: skipQuickUnlock,
      actions: [
        // Another vault may already be open here. The menu would let
        // someone manage it, even change its password.
        if (AndroidPopupSession.unlockRequest == null) ...[
          AppBarMenu.createOverflowMenuButton(
            context,
            isOnOpenFileScreen: true,
            secondaryBuilder: (context) {
              return [
                PopupMenuItem(
                  value: () {
                    Navigator.of(context).push(OnboardingScreen.route());
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.tour),
                    title: Text(loc.onboardingBackToOnboarding),
                    subtitle: Text(loc.onboardingBackToOnboardingSubtitle),
                  ),
                ),
              ];
            },
          ),
        ],
      ],
    );
  }
}

class ProgressOverlay extends StatelessWidget {
  const ProgressOverlay({super.key, required this.child, this.task});

  final FutureTask? task;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final task = this.task;

    return Stack(
      children: <Widget>[
        child,
        Positioned.fill(
          child: AnimatedCrossFade(
            firstChild: task == null
                ? Container()
                : Container(
                    color: Colors.black12,
                    child: Center(
                      child: Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(8),
                          ),
                        ),
                        padding: const EdgeInsets.all(32),
                        child: ValueListenableBuilder<FutureTask>(
                          valueListenable: task,
                          builder: (context, value, child) {
                            _logger.fine(
                              'Generating progress dialog'
                              ' with label ${value.progressLabel}',
                            );
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const CircularProgressIndicator(),
                                ...?(value.progressLabel == null
                                    ? null
                                    : [
                                        const SizedBox(height: 16),
                                        Text(value.progressLabel!),
                                      ]),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
            secondChild: Container(),
            crossFadeState: task != null
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            duration: const Duration(milliseconds: 200),
          ),
        ),
      ],
    );
  }
}

class SelectFileWidget extends StatefulWidget {
  const SelectFileWidget({
    super.key,
    this.skipQuickUnlock = false,
    this.actions,
  });

  final bool skipQuickUnlock;
  final List<Widget>? actions;

  @override
  _SelectFileWidgetState createState() => _SelectFileWidgetState();
}

class _SelectFileWidgetState extends State<SelectFileWidget>
    with FutureTaskStateMixin {
  bool _quickUnlockAttempted = false;
  bool _showLinuxAppArmorMessage = false;
  @NonNls
  static const _linuxAppArmorCommand =
      'snap connect authpass:password-manager-service';
  int counter = 0;

  /// Vaults in the browser without a record, not even one of another tab.
  Set<String> _lostWebUuids = {};
  StreamSubscription<void>? _changesInOtherTabs;

  @override
  void initState() {
    super.initState();
    // For the names of the servers in the list.
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
    if (AuthPassPlatform.isWeb) {
      _refreshWebFiles();
      _changesInOtherTabs = FileSourceWeb.changesInOtherTabs.listen(
        (_) => _refreshWebFiles(),
      );
    }
  }

  @override
  void dispose() {
    _changesInOtherTabs?.cancel();
    super.dispose();
  }

  Future<void> _refreshWebFiles() async {
    final appData = await context.read<AppDataBloc>().refresh();
    if (mounted) {
      setState(() => _lostWebUuids = appData.lostWebUuids.toSet());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _logger.finer('didChangeDependencies ${widget.skipQuickUnlock}');
    if (!widget.skipQuickUnlock) {
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        _checkQuickUnlock();
      });
    }
    _linuxAppArmorCheck();
    //      Future<int>.delayed(const Duration(seconds: 5))
    //        .then((value) => _checkQuickUnlock());
    //    _checkQuickUnlock();
  }

  Future<bool> _linuxAppArmorCheck() async {
    if (!AuthPassPlatform.isLinux) {
      return true;
    }
    final isError = await BiometricStorage().linuxCheckAppArmorError();
    if (isError != _showLinuxAppArmorMessage) {
      setState(() {
        _showLinuxAppArmorMessage = isError;
      });
    }
    return !isError;
  }

  @override
  void didUpdateWidget(covariant SelectFileWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _logger.finer('didUpdateWidget --- ${oldWidget != widget}');
    if (oldWidget != widget && !widget.skipQuickUnlock) {
      _checkQuickUnlock();
    }
  }

  Future<void> _checkQuickUnlock() {
    final loc = AppLocalizations.of(context);
    return asyncRunTask((progress) async {
      if (_quickUnlockAttempted) {
        _logger.fine('_checkQuickUnlock already did quick unlock. skipping.');
        return;
      }
      _quickUnlockAttempted = true;
      progress.progressLabel = loc.quickUnlockingFiles;
      final kdbxBloc = Provider.of<KdbxBloc>(context, listen: false);
      if (kdbxBloc.openedFilesWithSources.isNotEmpty) {
        _logger.fine(
          'We already have files open. Not attempting quick unlock.',
        );
        return;
      }
      _logger.finer(
        'opening quick unlock. ${++counter} $_quickUnlockAttempted $mounted',
      );
      final opened = await kdbxBloc.reopenQuickUnlock(loc, progress);
      if (!mounted) {
        return;
      }
      // Quick Unlock can succeed for only excluded vaults. Keep the chooser
      // available instead of replacing it with a picker that cannot fill.
      if (AndroidPopupSession.isPicker &&
          AndroidAutofillRequest.eligibleVaults(kdbxBloc).isEmpty) {
        if (ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        final recent = AndroidPopupSession.soleVault(context.read<AppData>());
        if (recent != null &&
            !kdbxBloc.openedFiles.values.any(
              (file) => file.openedFile.uuid == recent.uuid,
            )) {
          final source = recent.toFileSource(context.read<CloudStorageBloc>());
          if (source is FileSourceCloudStorage && source.isStorageUnknown) {
            // No password opens it. A tap in the list tells why.
            return;
          }
          // Leave the chooser underneath for Back and switching files.
          unawaited(
            Navigator.of(context).push(CredentialsScreen.route(source)),
          );
        }
        return;
      }
      _logger.info(
        'opened $opened files with quick unlock. ${kdbxBloc.openedFilesKdbx.isNotEmpty}',
      );
      if (opened > 0 && kdbxBloc.openedFilesKdbx.isNotEmpty) {
        //          if (AuthPassPlatform.isMacOS) {
        //            _logger.fine('Lets chill for a second.');
        //            await Future<int>.delayed(const Duration(seconds: 3));
        //            _logger.fine('calling setState');
        //            setState(() {});
        //            _logger.fine('Lets chill for a second.');
        //            await Future<int>.delayed(const Duration(seconds: 3));
        //          }
        _logger.finer('Pushing main app scaffold. (mounted: $mounted)');
        final navigator = Navigator.of(context);
        final due =
            AndroidPopupSession.isAutofill ||
                // Something else came first, for example a file to open.
                ModalRoute.of(context)?.isCurrent == false
            ? null
            : PractiseScreen.due(kdbxBloc, context.read<AppData>());
        showInsteadOfChooser(context, MainAppScaffold.route());
        if (due != null) {
          unawaited(navigator.push(PractiseScreen.route(due)));
        }
        //          WidgetsBinding.instance.scheduleFrameCallback((timeStamp) {
        //            _logger.fine('Frame Callback. adding post frame callback.');
        //            WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        //              _logger
        //                  .finer('post frame callback. $timeStamp / mounted:$mounted');
        //              if (mounted) {
        //                unawaited(Navigator.of(context)
        //                    .pushReplacement(MainAppScaffold.route()));
        //              }
        //            });
        //          });
      }
    }, label: loc.quickUnlockingFiles);
  }

  @override
  Widget build(BuildContext context) {
    final cloudStorageBloc = context.watch<CloudStorageBloc>();
    final loc = AppLocalizations.of(context);
    final appData = context.watch<AppData>();
    // One can have been opened or deleted since.
    final lostUuids = appData.lostWebUuids
        .where(_lostWebUuids.contains)
        .toList();
    final recentFiles = [
      for (final (index, file)
          in appData.recentFiles
              .where(
                (file) =>
                    !AndroidPopupSession.isAutofill ||
                    file.autofillEnabledOrDefault,
              )
              .indexed) ...[
        // This list is the only way to a vault which the browser stores.
        if (index < 5 || file.sourceType == OpenedFilesSourceType.LocalWeb) ...[
          file,
        ],
      ],
      for (final uuid in lostUuids) ...[
        OpenedFile.lostWebFile(
          uuid,
          // Several need something to tell them apart.
          name: lostUuids.length > 1
              ? '${loc.unnamedFilePlaceholder} · ${uuid.split('-').first}' // NON-NLS
              : loc.unnamedFilePlaceholder,
        ),
      ],
    ];
    final isFirstRun = recentFiles.isEmpty && !AndroidPopupSession.isAutofill;
    return SetupScaffold(
      title: isFirstRun ? loc.setupHeadline : loc.recentVaultsTitle,
      lead: isFirstRun
          ? loc.setupLead
          : recentFiles.isEmpty
          ? loc.noFilesHaveBeenOpenYet
          : null,
      actions: widget.actions,
      wrapBody: (body) => ProgressOverlay(task: task, child: body),
      children: [
        if (_showLinuxAppArmorMessage) ...[
          _linuxAppArmorWarning(loc),
        ],
        if (recentFiles.isNotEmpty) ...[
          for (final file in recentFiles) ...[
            _RecentVaultTile(
              file: file,
              source: file.toFileSource(cloudStorageBloc),
              onTap: _loadAndGoToCredentials,
              onDeleted: () {
                // [AppData] does not change if it did not know the vault.
                if (mounted) {
                  setState(() {});
                }
              },
            ),
          ],
          const Divider(height: 24),
        ],
        VaultChoices(explain: isFirstRun),
      ],
    );
  }

  Widget _linuxAppArmorWarning(AppLocalizations loc) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          loc.linuxAppArmorWarning,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall!.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.error,
          ),
        ),
        LinkButton(
          icon: const Icon(AppIcons.copy),
          onPressed: () async {
            await Clipboard.setData(
              const ClipboardData(text: _linuxAppArmorCommand),
            );
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(loc.copiedToClipboard),
                ),
              );
            await _linuxAppArmorCheck();
          },
          child: const Text(
            _linuxAppArmorCommand,
            style: AuthPassTheme.monoStyle,
            maxLines: null,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  /// Gets the access which was missing to open [source], and opens it.
  Future<void> _regainAccessAndRetry(FileSourceCloudStorage source) async {
    final accessible = await CloudStorageAuthentication.regainAccess(
      context,
      source,
    );
    if (accessible != null && mounted) {
      _loadAndGoToCredentials(accessible);
    }
  }

  Future<void> _openFromOtherAccount(FileSourceCloudStorage source) async {
    final choice = await Navigator.of(context).push(
      CloudOtherAccountScreen.route(
        source,
        hasCopy: source.lastContent != null,
      ),
    );
    if (!mounted) {
      return;
    }
    switch (choice) {
      case OtherAccountChoice.signedIn:
        _loadAndGoToCredentials(source);
      case OtherAccountChoice.copy:
        await _openCopy(source, OfflineReason.otherAccount);
      case null:
        break;
    }
  }

  /// Opens the copy on this device. `OfflineCopyNotice` tells the reason then.
  Future<void> _openCopy(FileSource source, OfflineReason? reason) async {
    final accessible = await Navigator.of(
      context,
    ).push(CredentialsScreen.route(source, copyReason: reason));
    if (accessible != null && mounted) {
      _loadAndGoToCredentials(accessible);
    }
  }

  void _loadAndGoToCredentials(FileSource source) {
    final loc = AppLocalizations.of(context);
    asyncRunTask((progress) => _open(source), label: loc.loadingFile);
    setState(() {});
  }

  Future<void> _open(FileSource source) async {
    final loc = AppLocalizations.of(context);
    try {
      await source.content().last;
    } catch (error) {
      _logger.fine('Error while trying to load file source $source');
      if (!mounted) {
        return;
      }
      if (error is UnknownStorageException) {
        // Nothing is loading any more behind it.
        unawaited(
          DialogUtils.showSimpleAlertDialog(
            context,
            loc.unknownStorageTitle,
            loc.unknownStorageText(source.displayName),
            routeAppend: 'unknownStorage',
          ),
        );
        return;
      }
      if (error is StorageOtherAccountException) {
        return await _openFromOtherAccount(error.source);
      }
      final reason = OfflineReason.of(error);
      if (reason != null && source.lastContent != null) {
        return await _openCopy(
          source,
          // AuthPass only compares the vault with its copy once that is open, so
          // nothing is wrong yet.
          reason == OfflineReason.moved ? null : reason,
        );
      }
      if (error is StorageMovedException) {
        return await _showMovedNoCopy(context, error.source);
      }
      if (error is StorageAccessRequiredException) {
        unawaited(_regainAccessAndRetry(error.source));
        return;
      }
      if (error is StorageUnreachableException) {
        return await DialogUtils.showNoConnection(
          context,
          loc.noConnectionNoCopy(
            source.storageNameOnScreen(loc) ?? error.storageName,
            source.displayName,
          ),
        );
      }
      if (reason == OfflineReason.serverTrouble) {
        return await _showServerTroubleNoCopy(context, source);
      }
      unawaited(
        DialogUtils.showErrorDialog(
          context,
          loc.errorLoadFileFromSourceTitle,
          loc.errorLoadFileFromSourceBody(source.displayPath, error),
          error: error,
        ),
      );
      rethrow;
    }
    if (mounted) {
      await Navigator.of(context).push(CredentialsScreen.route(source));
    }
  }
}

/// A vault which was open before, with its place in words. The exact path is
/// one step further.
class _RecentVaultTile extends StatelessWidget {
  const _RecentVaultTile({
    required this.file,
    required this.source,
    required this.onTap,
    required this.onDeleted,
  });

  final OpenedFile file;
  final FileSource source;
  final ValueChanged<FileSource> onTap;

  /// Called after the copy in the browser was deleted.
  final VoidCallback onDeleted;

  /// A cloud storage of which nothing is known anymore throws.
  String _orEmpty(String Function() describe) {
    try {
      return describe();
    } catch (e) {
      return CharConstants.empty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    // For the name of the account.
    context.watch<CloudStorageBloc?>();
    final location = _orEmpty(() => source.location(loc));
    final color = file.color;
    return SetupTile(
      leading: source.displayIcon.iconData.widget(
        color: colors.onSurfaceVariant,
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              source.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (color != null) ...[
            const SizedBox(width: 8),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: colors.outline, width: 0.5),
              ),
            ),
          ],
        ],
      ),
      subtitle: location,
      trailing: IconButton(
        tooltip: loc.recentVaultDetails(source.displayName),
        onPressed: () => _showDetails(context, location),
        icon: const Icon(AppIcons.more),
      ),
      onTap: () => onTap(source),
      onLongPress: () => _showDetails(context, location),
    );
  }

  Future<void> _showDetails(BuildContext context, String location) =>
      showDialog<void>(
        context: context,
        routeSettings: const RouteSettings(name: '/dialog/recentVault'),
        builder: (dialogContext) {
          final loc = AppLocalizations.of(context);
          final theme = Theme.of(context);
          return AlertDialog(
            scrollable: true,
            title: Text(source.displayName),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(location),
                const SizedBox(height: 16),
                Text(loc.databasePath, style: theme.textTheme.labelMedium),
                SelectableText(
                  _orEmpty(() => source.displayPath),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              // Hiding the only way to a vault would leave its copy behind.
              if (file.sourceType == OpenedFilesSourceType.LocalWeb) ...[
                TextButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    unawaited(_delete(context));
                  },
                  child: Text(loc.deleteAction),
                ),
              ] else ...[
                TextButton(
                  onPressed: () async {
                    await _forget(
                      context.read<AppDataBloc>(),
                      context.read<KdbxBloc>(),
                    );
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                  },
                  child: Text(loc.removerecentfile),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  MaterialLocalizations.of(context).closeButtonLabel,
                ),
              ),
            ],
          );
        },
      );

  Future<void> _forget(AppDataBloc appDataBloc, KdbxBloc kdbxBloc) async {
    await appDataBloc.update((builder, data) {
      // Another tab can have changed its name.
      builder.previousFiles.removeWhere((other) => other.uuid == file.uuid);
    });
    await kdbxBloc.onAutofillChanged?.call();
    if (source case final FileSourceCloudStorage source) {
      try {
        await source.deleteCache();
      } on Exception catch (error, stackTrace) {
        // Without details, which can have the path.
        _logger.warning(
          'Unable to remove a copy. ${error.runtimeType}',
          null,
          stackTrace,
        );
      }
    }
  }

  /// Deletes the copy in the browser, after offering to download it.
  Future<void> _delete(BuildContext context) async {
    final appDataBloc = context.read<AppDataBloc>();
    final kdbxBloc = context.read<KdbxBloc>();
    // Never ask with an old name, or without one that another tab knows.
    final stored = await appDataBloc.refresh();
    if (!context.mounted) {
      return;
    }
    final name = stored.recentFileByUuid(file.uuid)?.name ?? source.displayName;
    final confirmed = await showDialog<bool>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/deleteStoredVault'),
      builder: (context) {
        final loc = AppLocalizations.of(context);
        return AlertDialog(
          scrollable: true,
          title: Text(loc.deleteStoredVaultTitle(name)),
          content: Text(loc.deleteStoredVaultBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            // Leaves the question open. The browser does not tell whether the
            // download worked, so only the user can.
            TextButton(
              onPressed: () => _download(context),
              child: Text(loc.deleteStoredVaultDownload),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(loc.deleteAction),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    FileSourceWeb.deleteStored(file.uuid);
    // The list leaves out a record whose copy is gone, so it need not wait.
    onDeleted();
    await _forget(appDataBloc, kdbxBloc);
  }

  Future<void> _download(BuildContext context) async {
    try {
      final content = await source.content().last;
      await downloadVault(source, content.content);
    } catch (error, stackTrace) {
      _logger.warning('Unable to download a vault.', error, stackTrace);
      if (context.mounted) {
        final loc = AppLocalizations.of(context);
        await DialogUtils.showErrorDialog(
          context,
          loc.errorLoadFileFromSourceTitle,
          loc.errorLoadFileFromSourceBody(source.displayPath, error),
          error: error,
        );
      }
    }
  }
}

/// Without a copy, nothing tells whether the vault at the new address of its
/// server is the same one.
Future<void> _showMovedNoCopy(
  BuildContext context,
  FileSourceCloudStorage source,
) => DialogUtils.showSimpleAlertDialog(
  context,
  null,
  AppLocalizations.of(context).storageMovedNoCopy(
    source.provider.nameOnScreen,
    source.displayName,
  ),
  routeAppend: 'storageMoved',
);

/// Tells that [source] can't be opened now, neither from its storage nor from a
/// copy.
Future<void> _showServerTroubleNoCopy(BuildContext context, FileSource source) {
  final loc = AppLocalizations.of(context);
  return DialogUtils.showSimpleAlertDialog(
    context,
    null,
    [
      loc.offlineServerTrouble(
        source.storageNameOnScreen(loc) ?? source.displayName,
      ),
      loc.serverTroubleNoCopy(source.displayName),
    ].join(Nls.SP),
    routeAppend: 'serverTrouble',
  );
}

class CredentialsScreen extends StatefulWidget {
  const CredentialsScreen({
    super.key,
    required this.kdbxFilePath,
    this.verifyDraft,
    this.copyReason,
  });

  final bool Function(String, Uint8List?)? verifyDraft;

  /// Set if only the copy on this device can be opened, and why.
  final OfflineReason? copyReason;

  /// With [copyReason], returns the vault to open instead if the user got access
  /// to its storage meanwhile.
  static Route<FileSource> route(
    FileSource kdbxFilePath, {
    OfflineReason? copyReason,
  }) => MaterialPageRoute<FileSource>(
    settings: const RouteSettings(name: '/credentials'),
    builder: (context) => CredentialsScreen(
      kdbxFilePath: kdbxFilePath,
      copyReason: copyReason,
    ),
  );

  final FileSource kdbxFilePath;

  @override
  _CredentialsScreenState createState() => _CredentialsScreenState();
}

abstract class KeyFile {
  Future<Uint8List> readAsBytes();

  String? get displayName;
}

class KeyFileFile implements KeyFile {
  KeyFileFile(this.file);

  final XFile file;

  @override
  Future<Uint8List> readAsBytes() async {
    return await file.readAsBytes();
  }

  @override
  String get displayName => file.path;
}

class KeyFileInfo implements KeyFile {
  KeyFileInfo({required this.fileInfo, required this.bytes});

  final FileInfo fileInfo;
  final Uint8List bytes;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  String? get displayName => fileInfo.fileName;
}

class _CredentialsScreenState extends State<CredentialsScreen> {
  /// Takes its color from the band.
  static const _bandLabel = TextStyle(fontSize: 13);

  final _messageKey = GlobalKey();
  final _passwordFocus = FocusNode();

  /// The password which was just rejected.
  String? _invalidPassword;

  final _controller = TextEditingController();
  Future<bool>? _loadingFile;

  late KdbxBloc _kdbxBloc;
  bool _biometricQuickUnlockSupported = false;
  bool? _biometricQuickUnlockActivated;

  KeyFile? _keyFile;
  AndroidCredentialLock? _lock;
  int _attempt = 0;

  void _resetCredentials() {
    setState(() {
      _attempt++;
      _invalidPassword = null;
      _keyFile = null;
      _loadingFile = null;
      _controller.clear();
    });
  }

  Future<void> _pickMobileKeyFile() async {
    final verifying = widget.verifyDraft != null;
    if (verifying) {
      _controller.clear();
    }
    final picker = MobileFilePicker(context);
    final selected = await picker.pick(context, verifyingDraft: verifying);
    if (selected != null && picker.isCurrent) {
      _useKeyFile(KeyFileInfo(fileInfo: selected.info, bytes: selected.bytes));
    }
  }

  /// Like [CredentialsScreen.copyReason], until the current version is there.
  OfflineReason? _copyReason;

  @override
  void initState() {
    super.initState();
    _lock = context.read<AndroidCredentialLock?>();
    _lock?.addListener(_resetCredentials);
    _copyReason = widget.copyReason;
    if (widget.verifyDraft != null || (_copyReason?.needsSignIn ?? false)) {
      // The storage has just refused.
      return;
    }
    unawaited(
      (() async {
        _logger.finest('Precaching...');
        try {
          await widget.kdbxFilePath.contentPreCache();
          if (mounted && _copyReason != null) {
            // Unlocking uses the current version now, which can have the
            // password that was wrong for the copy.
            setState(() {
              _copyReason = null;
              _invalidPassword = null;
            });
          }
        } catch (e) {
          final reason = OfflineReason.of(e);
          if (reason == null) {
            rethrow;
          }
          // Unlocking uses the copy on this device, or tells about it.
          _logger.info('Unable to precache. ($reason)');
        }
      })(),
    );
  }

  @override
  void dispose() {
    _lock?.removeListener(_resetCredentials);
    _controller.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _kdbxBloc = Provider.of<KdbxBloc>(context);
    if (widget.verifyDraft != null || AndroidPopupSession.isAutofill) {
      return;
    }
    _kdbxBloc.quickUnlockStorage.supportsBiometricKeyStore().then(
      (biometricQuickUnlock) {
        if (mounted) {
          setState(() {
            _biometricQuickUnlockSupported = biometricQuickUnlock;
            _biometricQuickUnlockActivated ??= true;
          });
        }
      },
    );
  }

  /// Whether what is entered was tried already.
  bool get _isRejected =>
      _invalidPassword != null && _controller.text == _invalidPassword;

  Future<void> _pickKeyFile() async {
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      await _pickMobileKeyFile();
    } else {
      final file = await openFile();
      if (file != null) {
        _useKeyFile(KeyFileFile(file));
      }
    }
  }

  /// Another key file can make the same password valid, including an empty
  /// one with a key file alone.
  void _useKeyFile(KeyFile? keyFile) {
    if (mounted) {
      setState(() {
        _keyFile = keyFile;
        _invalidPassword = null;
      });
    }
  }

  void _reject(String password) {
    setState(() {
      _invalidPassword = password;
    });
    _passwordFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      final message = _messageKey.currentContext;
      if (message == null || !message.mounted) {
        return;
      }
      // With large text, the message can also be above the button. The start
      // comes last, because that is what to read if not all of it fits.
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(message, alignmentPolicy: policy);
      }
    });
  }

  String _location(AppLocalizations loc) {
    // For the name of the account.
    context.watch<CloudStorageBloc?>();
    final source = widget.kdbxFilePath;
    final location = source.location(loc);
    final lastOpened = widget.verifyDraft != null
        ? null
        : context
              .watch<AppData?>()
              ?.recentFileByUuid(source.uuid)
              ?.lastOpenedAt
              ?.toLocal();
    if (lastOpened == null) {
      return location;
    }
    final now = clock.now();
    return switch (DateTime.utc(now.year, now.month, now.day)
        .difference(
          DateTime.utc(lastOpened.year, lastOpened.month, lastOpened.day),
        )
        .inDays) {
      0 => loc.vaultOpenedToday(location),
      1 => loc.vaultOpenedYesterday(location),
      _ => loc.vaultOpenedOn(
        location,
        MaterialLocalizations.of(context).formatShortDate(lastOpened),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loc = AppLocalizations.of(context);
    final notices = [
      if (widget.verifyDraft != null && _kdbxBloc.preserveOnLock) ...[
        loc.unlockDrafts,
      ],
      ?widget.kdbxFilePath.saveNotice(loc),
    ];
    final busy = _loadingFile != null;
    return Scaffold(
      backgroundColor: colors.lockedSurface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final notice in notices) ...[
                    Text(notice, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                  ],
                  KeyShape(
                    top: _vaultBand(loc, theme, busy: busy),
                    middle: _passwordBand(loc, theme),
                    bottom: _keyFileBand(loc, theme),
                  ),
                  if (_isRejected) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      key: _messageKey,
                      liveRegion: true,
                      child: Text(
                        _keyFile == null
                            ? loc.unlockWrongPassword
                            : loc.unlockWrongPasswordOrKeyFile,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                    ..._copyHint(loc, theme),
                  ],
                  const SizedBox(height: 16),
                  if (_biometricQuickUnlockSupported) ...[
                    MergeSemantics(
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(quickUnlockTexts(loc).title),
                          value: _biometricQuickUnlockActivated ?? false,
                          onChanged: (value) => setState(() {
                            _biometricQuickUnlockActivated = value;
                          }),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SetupButton(
                    key: const ValueKey('continue'),
                    icon: AppIcons.lock,
                    label: loc.unlockVaultAction,
                    busy: busy,
                    onPressed: _tryUnlock,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The master password can have changed on another device since the copy was
  /// made. Then the new one is right, but doesn't open it.
  List<Widget> _copyHint(AppLocalizations loc, ThemeData theme) {
    final source = widget.kdbxFilePath;
    final reason = _copyReason;
    if (reason == null || source is! FileSourceCloudStorage) {
      return const [];
    }
    final storage = source.provider.nameOnScreen;
    return [
      const SizedBox(height: 12),
      Text(loc.unlockCopyPassword, style: theme.textTheme.bodyLarge),
      if (reason == OfflineReason.noAccess) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinkButton(
            padding: EdgeInsets.zero,
            onPressed: _loadingFile == null && !_isRegaining
                ? () => _regainAccess(source)
                : null,
            child: Text(
              source.provider is CloudStorageFileChooser
                  ? loc.cloudStorageChooseVault
                  : loc.unlockCopySignIn(storage),
            ),
          ),
        ),
      ],
    ];
  }

  bool _isRegaining = false;

  Future<void> _regainAccess(FileSourceCloudStorage source) async {
    setState(() => _isRegaining = true);
    try {
      final provider = source.provider;
      final accessible = provider is CloudStorageFileChooser
          ? await CloudStorageAuthentication.regainAccess(context, source)
          : await CloudStorageAuthentication.signIn(context, provider)
          ? source
          : null;
      if (accessible != null && mounted) {
        Navigator.of(context).pop(accessible);
      }
    } finally {
      if (mounted) {
        setState(() => _isRegaining = false);
      }
    }
  }

  KeyBand _vaultBand(
    AppLocalizations loc,
    ThemeData theme, {
    required bool busy,
  }) {
    // The vault is open already, only its password is asked for.
    final canChange = widget.verifyDraft == null;
    return KeyBand(
      position: KeyBandPosition.top,
      tooltip: canChange ? loc.unlockOtherVault : null,
      onTap: canChange && !busy
          ? () => SelectFileScreen.navigateBack(context)
          : null,
      trailing: [
        if (canChange) ...[
          const Icon(AppIcons.expandMore),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_location(loc), style: _bandLabel),
          Semantics(
            header: true,
            child: Text(
              widget.kdbxFilePath.displayName,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.onKeyTop,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  KeyBand _passwordBand(AppLocalizations loc, ThemeData theme) {
    final color = theme.colorScheme.onKeyMiddle;
    return KeyBand(
      position: KeyBandPosition.middle,
      child: TextSelectionTheme(
        data: TextSelectionThemeData(
          cursorColor: color,
          selectionColor: color.withValues(alpha: 0.3),
          selectionHandleColor: color,
        ),
        child: PasswordInputField(
          key: ValueKey(_attempt),
          controller: _controller,
          focusNode: _passwordFocus,
          labelText: loc.masterPasswordLabel,
          textInputAction: TextInputAction.done,
          // The message and the button below.
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 170),
          style: TextStyle(color: color, fontSize: 18),
          decoration: InputDecoration(
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            floatingLabelBehavior: FloatingLabelBehavior.always,
            // A label above the field is drawn at three quarters.
            floatingLabelStyle: _bandLabel.copyWith(
              color: color,
              fontSize: 13 / 0.75,
            ),
            suffixIconColor: color,
          ),
          onChanged: (value) => setState(() {}),
          onEditingComplete: _tryUnlock,
        ),
      ),
    );
  }

  KeyBand _keyFileBand(AppLocalizations loc, ThemeData theme) {
    final keyFile = _keyFile;
    return KeyBand(
      position: KeyBandPosition.bottom,
      tooltip: loc.useKeyFile,
      onTap: _pickKeyFile,
      trailing: [
        if (keyFile != null) ...[
          IconButton(
            tooltip: loc.keyFileRemove,
            icon: const Icon(AppIcons.close),
            onPressed: () => _useKeyFile(null),
          ),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.keyFileLabel, style: _bandLabel),
          Text(
            keyFile == null
                ? loc.keyFileNone
                : path.basename(keyFile.displayName ?? loc.keyFileLabel),
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onKeyBottom,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Future<void> _tryUnlock() async {
    if (!_isRejected && _loadingFile == null) {
      final deps = Provider.of<Deps>(context, listen: false);
      final loc = AppLocalizations.of(context);
      final analytics = deps.analytics;
      final kdbxBloc = deps.kdbxBloc;
      final attempt = _attempt;
      final pw = _controller.text;
      final keyFileContents = await _keyFile?.readAsBytes();
      if (!mounted || attempt != _attempt) {
        return;
      }
      final verify = widget.verifyDraft;
      if (verify != null) {
        if (!verify(pw, keyFileContents)) {
          _reject(pw);
        }
        return;
      }
      final stopWatch = Stopwatch();
      var restored = false;
      try {
        stopWatch.start();
        final openFileStream = kdbxBloc.openFileWithPassword(
          widget.kdbxFilePath,
          password: pw,
          keyFile: keyFileContents,
          addToQuickUnlock:
              !AndroidPopupSession.isAutofill &&
              (_biometricQuickUnlockActivated ?? false),
        );
        // TODO handle subsequent errors.
        final openIt = StreamIterator(openFileStream);
        _loadingFile = openIt.moveNext();
        setState(() {});
        final result = await _loadingFile;
        if (result != true || !mounted || attempt != _attempt) {
          await openIt.cancel();
          return;
        }
        _logger.info('waited for file $result');
        final fileResult = openIt.current;
        analytics.trackTiming(
          'tryUnlockFile',
          fileResult.unlockStopwatch!.elapsedMilliseconds,
        );
        analytics.events.trackTryUnlock(action: TryUnlockResult.success);
        final fileSource = fileResult.kdbxOpenedFile!.fileSource;
        unawaited(
          kdbxBloc.continueLoadInBackground(
            openIt,
            debugName: fileSource.displayName,
            fileSource: fileSource,
          ),
        );
        await Navigator.of(
          context,
        ).pushAndRemoveUntil(MainAppScaffold.route(), (route) => false);
      } on KdbxInvalidKeyException catch (e, stackTrace) {
        if (attempt != _attempt) {
          return;
        }
        _logger.fine('Invalid credentials.', e, stackTrace);
        analytics.trackTiming(
          'tryUnlockFile',
          stopWatch.elapsedMilliseconds,
        );
        analytics.events.trackTryUnlock(
          action: TryUnlockResult.invalidCredential,
        );
        if (!mounted) {
          _logger.warning(
            'Credential screen no longer mounted when handling error.',
          );
          return;
        }
        _reject(pw);
      } on FileAlreadyOpenException catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        _logger.fine('File already open.', e, stackTrace);
        analytics.trackTiming(
          'tryUnlockFile',
          stopWatch.elapsedMilliseconds,
        );
        analytics.events.trackTryUnlock(action: TryUnlockResult.alreadyOpen);
        // Nothing went wrong, so there is nothing to report.
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.errorOpenFileAlreadyOpenTitle,
          loc.errorOpenFileAlreadyOpenBody(
            e.newFile.body.meta.databaseName.get()!,
            e.openFileSource.pathOnScreen,
            e.newFileSource.pathOnScreen,
          ),
          routeAppend: 'error/errorOpenFile',
        );
      } on InterruptedSaveException catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        _logger.warning('File was damaged by a save.', e, stackTrace);
        if (AndroidPopupSession.isPicker) {
          // It must not write. Only the app itself offers to restore the file.
          await _handleOpenError(
            analytics: analytics,
            result: TryUnlockResult.failure,
            errorTitle: loc.errorUnlockFileTitle,
            errorBody: loc.interruptedSaveOpenApp(
              widget.kdbxFilePath.displayName,
            ),
            error: e,
            stopWatch: stopWatch,
          );
          return;
        }
        analytics.trackTiming(
          'tryUnlockFile',
          stopWatch.elapsedMilliseconds,
        );
        analytics.events.trackTryUnlock(action: TryUnlockResult.failure);
        restored = await _offerRestore(kdbxBloc, e);
      } on KdbxInvalidFileStructure catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        _logger.fine(
          'Invalid file structore for file ${widget.kdbxFilePath}',
          e,
          stackTrace,
        );
        await _handleOpenError(
          analytics: analytics,
          result: TryUnlockResult.invalidFileStructure,
          errorTitle: loc.errorOpenFileInvalidFileStructureTitle,
          errorBody: loc.errorOpenFileInvalidFileStructureBody(
            widget.kdbxFilePath.displayName,
          ),
          error: e,
          stopWatch: stopWatch,
        );
      } on StorageMovedException catch (e) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        analytics.events.trackTryUnlock(action: TryUnlockResult.failure);
        await _showMovedNoCopy(context, e.source);
      } on StorageUnreachableException catch (e) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        analytics.trackTiming(
          'tryUnlockFile',
          stopWatch.elapsedMilliseconds,
        );
        analytics.events.trackTryUnlock(action: TryUnlockResult.failure);
        await DialogUtils.showNoConnection(
          context,
          loc.noConnectionNoCopy(
            widget.kdbxFilePath.storageNameOnScreen(loc) ?? e.storageName,
            widget.kdbxFilePath.displayName,
          ),
        );
      } catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        if (OfflineReason.of(e) == OfflineReason.serverTrouble) {
          _logger.info('The server has a problem.', e);
          analytics.events.trackTryUnlock(action: TryUnlockResult.failure);
          await _showServerTroubleNoCopy(context, widget.kdbxFilePath);
          return;
        }
        _logger.fine('Unable to open kdbx file. ', e, stackTrace);
        await _handleOpenError(
          analytics: analytics,
          result: TryUnlockResult.failure,
          errorTitle: loc.errorUnlockFileTitle,
          errorBody: e is NotEnoughMemoryException
              ? loc.errorUnlockFileMemory(loc.vaultProtection)
              : loc.errorUnlockFileBody(e),
          error: e,
          stopWatch: stopWatch,
        );
      } finally {
        if (mounted && attempt == _attempt) {
          setState(() {
            _loadingFile = null;
          });
        } else {
          _logger.warning(
            'User navigated away from $runtimeType, '
            'not updating UI.',
          );
        }
      }
      if (restored && mounted && attempt == _attempt) {
        await _tryUnlock();
      }
    }
  }

  /// Returns whether the user wanted the file to be restored, and it was.
  Future<bool> _offerRestore(
    KdbxBloc kdbxBloc,
    InterruptedSaveException interrupted,
  ) async {
    final loc = AppLocalizations.of(context);
    final body = interrupted.storedNothing
        ? loc.unfinishedSaveBody
        : loc.interruptedSaveBody;
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.interruptedSaveTitle,
        content: body(
          interrupted.fileSource.displayName,
          context.read<FormatUtils>().formatDateFull(interrupted.copy.savedAt),
        ),
        positiveButtonText: loc.interruptedSaveRestore,
      ),
    );
    if (!confirmed) {
      return false;
    }
    try {
      await kdbxBloc.restoreInterruptedSave(interrupted);
      return true;
    } catch (e, stackTrace) {
      _logger.severe('Unable to restore the file.', e, stackTrace);
      if (mounted) {
        await DialogUtils.showSaveError(context, e);
      }
      return false;
    }
  }

  Future<void> _handleOpenError({
    required Analytics analytics,
    required TryUnlockResult result,
    required String errorTitle,
    required String errorBody,
    required Object error,
    required Stopwatch stopWatch,
  }) async {
    analytics.trackTiming(
      'tryUnlockFile',
      stopWatch.elapsedMilliseconds,
    );
    analytics.events.trackTryUnlock(action: result);
    await DialogUtils.showErrorDialog(
      context,
      errorTitle,
      errorBody,
      error: error,
      routeAppend: 'errorOpenFile',
    );
  }
}
