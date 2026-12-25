// FIXME need to fix this lint
// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:io' as io;

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/widgets/authpass_progress_indicator.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/theme_utils.dart';
import 'package:biometric_storage/biometric_storage.dart';
import 'package:file/file.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:filesystem_picker/filesystem_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import '../../theme.dart';

final _logger = Logger('authpass.select_file_screen');

class SelectFileScreen extends StatelessWidget {
  const SelectFileScreen({super.key, this.skipQuickUnlock = false});

  static Route<Object> route({bool skipQuickUnlock = false}) =>
      MaterialPageRoute(
        settings: const RouteSettings(name: '/selectFile'),
        builder: (context) => SelectFileScreen(
          skipQuickUnlock: skipQuickUnlock,
        ),
      );

  static Future<void> navigate(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).pushAndRemoveUntil(SelectFileScreen.route(), (_) => false);

  final bool skipQuickUnlock;

  @override
  Widget build(BuildContext context) {
    final cloudBloc = context.watch<Deps>().cloudStorageBloc;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.selectKeepassFile),
        actions: <Widget>[
          // Another vault may already be open here. The menu would let
          // someone manage it, even change its password.
          if (!AndroidPopupSession.isPasskey) ...[
            AppBarMenu.createOverflowMenuButton(
              context,
              isOnOpenFileScreen: true,
              secondaryBuilder: (context) {
                return [
                  PopupMenuItem(
                    value: () {
                      Navigator.of(context).pushAndRemoveUntil(
                        OnboardingScreen.route(),
                        (route) => false,
                      );
                    },
                    child: ListTile(
                      leading: const Icon(AppIcons.tour),
                      title: Text(loc.onboardingBackToOnboarding),
                      subtitle: Text(loc.onboardingBackToOnboardingSubtitle),
                    ),
                  ),
                  PopupMenuItem(
                    value: () async {
                      final navigator = Navigator.of(context);
                      final source = await showDialog<FileSourceUrl>(
                        context: context,
                        builder: (context) => SelectUrlDialog(),
                      );
                      if (source != null) {
                        // _loadAndGoToCredentials(source);
                        await navigator.push(CredentialsScreen.route(source));
                      }
                    },
                    child: ListTile(
                      key: const ValueKey('downloadFromUrl'),
                      leading: const Icon(AppIcons.link),
                      title: Text(loc.loadFromRemoteUrl),
                    ),
                  ),
                ];
              },
            ),
          ],
        ],
      ),
      body: Provider<CloudStorageBloc>.value(
        value: cloudBloc,
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: SelectFileWidget(
            skipQuickUnlock: skipQuickUnlock,
          ),
        ),
      ),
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
  });

  final bool skipQuickUnlock;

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

  @NonNls
  static const _openLocalMarker = 'local';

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
        unawaited(
          Navigator.of(context).pushReplacement(MainAppScaffold.route()),
        );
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
    final appData = Provider.of<AppData>(context);
    final appDataBloc = Provider.of<AppDataBloc>(context);
    final cloudStorageBloc = Provider.of<CloudStorageBloc>(context);
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ProgressOverlay(
      task: task,
      child: Container(
        alignment: Alignment.center,
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: <Widget>[
              ...?(_showLinuxAppArmorMessage
                  ? [
                      const SizedBox(height: 16),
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
                    ]
                  : null),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Text(
                  loc.selectKeepassFileLabel,
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 16,
                runSpacing: 16,
                children: <Widget>[
                  ...cloudStorageBloc.availableCloudStorage
                      .whereType<AuthPassCloudProvider>()
                      .map(
                        (cs) => SelectFileAction(
                          icon: cs.displayIcon.iconData,
                          label: cs.displayName,
                          onPressed: () async {
                            await _loadFromCloudStorage(context, cs);
                          },
                        ),
                      ),
                  SelectFileActionChrome(
                    child: PopupMenuButton(
                      tooltip: null,
                      onSelected: (value) async {
                        if (identical(value, _openLocalMarker)) {
                          await _openLocalOrInternalFile(context);
                        } else if (value is CloudStorageProvider) {
                          await _loadFromCloudStorage(context, value);
                        } else {
                          throw StateError('Invalid action choice $value');
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem<Object>(
                          value: _openLocalMarker,
                          child: ListTile(
                            leading: const Icon(AppIcons.localFile),
                            title: Text(loc.openLocalFile),
                          ),
                        ),
                        ...cloudStorageBloc.availableCloudStorage.map(
                          (cs) => PopupMenuItem<Object>(
                            value: cs,
                            child: ListTile(
                              leading: cs.displayIcon.iconData.widget(),
                              title: Text(loc.loadFrom(cs.displayName)),
                            ),
                          ),
                        ),
                      ],
                      child: SelectFileActionContent(
                        icon: .iconData(AppIcons.openFile),
                        label: loc.loadFromDropdownMenu,
                      ),
                      // icon: const FaIcon(FontAwesomeIcons.folderOpen),
                    ),
                  ),
                  SelectFileAction(
                    icon: .iconData(AppIcons.add),
                    label: loc.createNewFile,
                    secondary: true,
                    onPressed: () {
                      Navigator.of(context).push(CreateFile.route());
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              IntrinsicWidth(
                stepWidth: 100,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        loc.labelLastOpenFiles,
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      ...ListTile.divideTiles(
                        context: context,
                        tiles:
                            appData.recentFiles
                                .where(
                                  (file) =>
                                      !AndroidPopupSession.isAutofill ||
                                      file.autofillEnabledOrDefault,
                                )
                                .take(5)
                                .takeIfNotEmpty()
                                ?.map(
                                  (f) => OpenedFileTile(
                                    openedFile: f.toFileSource(
                                      cloudStorageBloc,
                                    ),
                                    color: f.color,
                                    onPressed: () {
                                      final source = f.toFileSource(
                                        cloudStorageBloc,
                                      );
                                      _loadAndGoToCredentials(source);
                                    },
                                    onLongPressed: () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (BuildContext context) {
                                          return SimpleDialog(
                                            title: Text(
                                              f
                                                  .toFileSource(
                                                    cloudStorageBloc,
                                                  )
                                                  .displayName
                                                  .toString(),
                                            ),
                                            children: [
                                              SimpleDialogOption(
                                                child: ListTile(
                                                  leading: const Icon(
                                                    AppIcons.remove,
                                                  ),
                                                  title: Text(
                                                    loc.removerecentfile,
                                                  ),
                                                ),
                                                onPressed: () async {
                                                  await appDataBloc.update((
                                                    builder,
                                                    data,
                                                  ) {
                                                    // Another tab can have
                                                    // changed its name.
                                                    builder.previousFiles
                                                        .removeWhere(
                                                          (file) =>
                                                              file.uuid ==
                                                              f.uuid,
                                                        );
                                                  });
                                                  Navigator.of(context).pop();
                                                },
                                              ),
                                            ],
                                          );
                                        },
                                      );
                                    },
                                  ),
                                ) ??
                            [
                              Padding(
                                padding: const EdgeInsets.all(4.0),
                                child: Text(
                                  loc.noFilesHaveBeenOpenYet,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadFromCloudStorage(
    BuildContext context,
    CloudStorageProvider cs,
  ) async {
    final source = await Navigator.of(
      context,
    ).push(CloudStorageSelector.route(cs, CloudStorageOpenConfig()));
    if (source != null) {
      await Navigator.of(
        context,
      ).push(CredentialsScreen.route(source.fileSource));
    }
  }

  Future<void> _openLocalOrInternalFile(BuildContext context) async {
    try {
      // on windows this can throw permission errors.
      // e.g. https://github.com/authpass/authpass/issues/301
      // https://forum.authpass.app/t/authpass-on-windows-11-cannot-open-a-local-kdbx-file-tries-to-access-my-music-folder/503
      final kdbxFiles = await _containsKdbxFiles(
        await PathUtils().getAppDocDirectory(ensureCreated: false),
      );
      if (kdbxFiles) {
        await showModalBottomSheet<void>(
          context: context,
          routeSettings: const RouteSettings(name: '/openfileLocal/chooser'),
          builder: (context) => OpenFileBottomSheet(
            openFilePickerWritable: () => _openLocalFile(context),
          ),
        );
        return;
      }
      _logger.fine('No kdbx files found, open FilePickerWritable');
    } catch (e, stackTrace) {
      _logger.fine(
        'Error while checking app doc directory for kdbx files.',
        e,
        stackTrace,
      );
      context.read<Analytics>().trackError(ErrorSource.openLocalFile);
    }
    await _openLocalFile(context);
  }

  Future<void> _openLocalFile(BuildContext context) async {
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      await _openIosAndAndroidLocalFilePicker();
    } else if (AuthPassPlatform.isWeb) {
      final file = await openFile();
      if (file == null) {
        return;
      }
      final source = await FileSourceWeb.fromPickedFile(
        file,
        uuid: AppDataBloc.createUuid(),
      );
      if (!context.mounted) {
        return;
      }
      await Navigator.of(context).push(CredentialsScreen.route(source));
    } else {
      final file = await openFile();
      if (file != null) {
        String? macOsBookmark;
        if (AuthPassPlatform.isMacOS) {
          macOsBookmark = await SecureBookmarks().bookmark(io.File(file.path));
        }
        await Navigator.of(context).push(
          CredentialsScreen.route(
            FileSourceLocal(
              FileSourceLocal.localFile(file.path),
              uuid: AppDataBloc.createUuid(),
              macOsSecureBookmark: macOsBookmark,
              filePickerIdentifier: null,
            ),
          ),
        );
      }
    }
  }

  Future<void> _openIosAndAndroidLocalFilePicker() async {
    final picker = MobileFilePicker(context);
    final selected = await picker.pick(context);
    if (!mounted || !picker.isCurrent || selected == null) {
      return;
    }
    final identifier = selected.info.toJsonString();
    final existing = context.read<AppData>().recentAndroidDocument(identifier);
    if (AndroidPopupSession.isAutofill &&
        existing != null &&
        !existing.autofillEnabledOrDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).autofillExcludedVault),
        ),
      );
      return;
    }
    await Navigator.of(context).push(
      CredentialsScreen.route(
        FileSourceLocal(
          FileSourceLocal.localFile(selected.path),
          uuid: existing?.uuid ?? AppDataBloc.createUuid(),
          filePickerIdentifier: identifier,
          initialCachedContent: FileContent(selected.bytes),
        ),
      ),
    );
  }

  Future<bool> _containsKdbxFiles(Directory dir) async {
    if (!dir.existsSync()) {
      return false;
    }
    await for (final f in dir.list(recursive: true)) {
      if (f is Directory) {
        continue;
      }
      _logger.finest('contains: ${dir.path}');
      if (f.path.endsWith(Env.KeePassExtension)) {
        // NON-NLS
        return true;
      }
    }
    return false;
  }

  void _loadAndGoToCredentials(FileSource source) {
    final loc = AppLocalizations.of(context);
    asyncRunTask((progress) {
      return source
          .content()
          .last
          .then((value) {
            return Navigator.of(context).push(CredentialsScreen.route(source));
          })
          .catchError((Object error, StackTrace stackTrace) {
            _logger.fine('Error while trying to load file source $source');
            DialogUtils.showErrorDialog(
              context,
              loc.errorLoadFileFromSourceTitle,
              loc.errorLoadFileFromSourceBody(source.displayPath, error),
            );
            return Future<dynamic>.error(error, stackTrace);
          });
    }, label: loc.loadingFile);
    setState(() {});
  }
}

class OpenFileBottomSheet extends StatelessWidget {
  const OpenFileBottomSheet({
    super.key,
    required this.openFilePickerWritable,
  });

  final Future<void> Function() openFilePickerWritable;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: 16,
        bottom: MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const ImageIcon(AssetImage('assets/images/logo_icon.png')),
            title: Text(loc.internalFile),
            subtitle: Text(loc.internalFileSubtitle),
            onTap: () async {
              final rootDirectory = await PathUtils().getAppDocDirectory(
                ensureCreated: true,
              );
              _logger.fine('Opening picker for $rootDirectory');
              final filePath = await FilesystemPicker.open(
                context: context,
                rootDirectory: rootDirectory,
                fsType: FilesystemType.file,
                allowedExtensions: [AppConstants.kdbxExtension],
                fileTileSelectMode: FileTileSelectMode.wholeTile,
              );
              if (filePath == null) {
                _logger.fine('User canceled FilesystemPicker.');
                return;
              }
              await Navigator.of(context).push(
                CredentialsScreen.route(
                  FileSourceLocal(
                    FileSourceLocal.localFile(filePath),
                    uuid: AppDataBloc.createUuid(),
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(AppIcons.localFile),
            title: Text(loc.filePicker),
            subtitle: Text(loc.filePickerSubtitle),
            onTap: () async {
              await openFilePickerWritable();
            },
          ),
        ],
      ),
    );
  }
}

class OpenedFileTile extends StatelessWidget {
  const OpenedFileTile({
    super.key,
    required this.openedFile,
    this.onPressed,
    this.onLongPressed,
    required this.color,
  });

  final FileSource openedFile;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPressed;
  final Color? color;

  String get _displayPath {
    try {
      return openedFile.displayPath;
    } catch (e) {
      return CharConstants.empty;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitleStyle = TextStyle(
      color:
          ListTileTheme.of(context).textColor ??
          theme.textTheme.bodySmall!.color,
    );
    return InkWell(
      onTap: onPressed,
      onLongPress: onLongPressed,
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          //        crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            openedFile.displayIcon.iconData.widget(
              color: ThemeUtil.iconColor(theme, color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    openedFile.displayName,
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                  Text(
                    _displayPath,
                    style: subtitleStyle,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  //              Divider(),
                ],
              ),
            ),
            IconButton(
              onPressed: onLongPressed,
              icon: const Icon(AppIcons.more),
            ),
          ],
        ),
      ),
    );
  }
}

class SelectFileActionChrome extends StatelessWidget {
  const SelectFileActionChrome({
    super.key,
    this.secondary = false,
    required this.child,
  });

  final Widget child;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 120,
        maxWidth: 120,
        minHeight: 96,
      ),
      // width: 120,
      // height: 96,
      child: Material(
        //      shape: Border.all(),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        color: secondary
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.primary,
        elevation: 4,
        child: child,
      ),
    );
  }
}

class SelectFileAction extends StatelessWidget {
  const SelectFileAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.secondary = false,
  });

  final IconDataWrapperBase icon;
  final String label;
  final bool secondary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SelectFileActionChrome(
      secondary: secondary,
      child: InkWell(
        onTap: onPressed,
        child: SelectFileActionContent(
          icon: icon,
          label: label,
          secondary: secondary,
        ),
      ),
    );
  }
}

class SelectFileActionContent extends StatelessWidget {
  const SelectFileActionContent({
    super.key,
    required this.icon,
    required this.label,
    this.secondary = false,
  });

  final IconDataWrapperBase icon;
  final String label;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = secondary
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onPrimary;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: DefaultTextStyle(
        style: theme.textTheme.bodyMedium!,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            icon.widget(
              color: color,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: color,
                letterSpacing: 0.9,
              ),
              strutStyle: const StrutStyle(leading: 0.2),
              //                    style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

class SelectUrlDialog extends StatefulWidget {
  @override
  _SelectUrlDialogState createState() => _SelectUrlDialogState();
}

class _SelectUrlDialogState extends State<SelectUrlDialog> {
  final _formKey = GlobalKey<FormState>();
  Uri? _enteredUrl;

  String? Function(String? urlString) _parseUrl(AppLocalizations loc) {
    return (urlString) {
      try {
        final uri = Uri.parse(urlString!);
        if (!uri.scheme.startsWith(nonNls('http'))) {
          // NON-NLS
          _logger.fine(
            'User entered url with invalid schema ${FormatUtils.anonymizeUrl(urlString)}',
          );
          return loc.loadFromUrlErrorEnterFullUrl;
        }
        _enteredUrl = uri;
        return null;
      } on FormatException catch (e) {
        _logger.fine(
          'User entered invalid url ${FormatUtils.anonymizeUrl(urlString!)}',
          e,
        );
        return loc.loadFromUrlErrorInvalidUrl;
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.loadFromUrl),
      content: Form(
        key: _formKey,
        child: TextFormField(
          validator: _parseUrl(loc),
          onSaved: _parseUrl(loc),
          decoration: InputDecoration(
            icon: const Icon(AppIcons.download),
            labelText: loc.loadFromUrlEnterUrl,
            hintText: nonNls('https://'),
          ),
          keyboardType: TextInputType.url,
          autofocus: true,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(loc.cancel),
        ),
        TextButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              _formKey.currentState!.save();
              Navigator.of(
                context,
              ).pop(FileSourceUrl(_enteredUrl, uuid: AppDataBloc.createUuid()));
            } else {
              Navigator.of(context).pop();
            }
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}

class CredentialsScreen extends StatefulWidget {
  const CredentialsScreen({
    super.key,
    required this.kdbxFilePath,
    this.verifyDraft,
  });

  final bool Function(String, Uint8List?)? verifyDraft;

  static Route<void> route(FileSource kdbxFilePath) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/credentials'),
    builder: (context) => CredentialsScreen(
      kdbxFilePath: kdbxFilePath,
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
  final _formKey = GlobalKey<FormState>();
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
    if (mounted && picker.isCurrent) {
      setState(() {
        _keyFile = selected == null
            ? null
            : KeyFileInfo(fileInfo: selected.info, bytes: selected.bytes);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _lock = context.read<AndroidCredentialLock?>();
    _lock?.addListener(_resetCredentials);
    if (widget.verifyDraft != null) {
      return;
    }
    unawaited(
      (() async {
        _logger.finest('Precaching...');
        await widget.kdbxFilePath.contentPreCache();
      })(),
    );
  }

  @override
  void dispose() {
    _lock?.removeListener(_resetCredentials);
    _controller.dispose();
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
      (biometricQuickUnlock) => setState(() {
        _biometricQuickUnlockSupported = biometricQuickUnlock;
        _biometricQuickUnlockActivated ??= true;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.credentialsAppBarTitle),
      ),
      body: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.verifyDraft != null && _kdbxBloc.preserveOnLock
                          ? loc.unlockDrafts
                          : loc.credentialLabel,
                    ),
                    Text(
                      widget.kdbxFilePath.displayName,
                      style: theme.textTheme.headlineMedium,
                    ),
                    Text(
                      widget.kdbxFilePath.displayPath,
                      style: theme.textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.kdbxFilePath.saveNotice(loc)
                        case final notice?) ...[
                      const SizedBox(height: 16),
                      Text(notice, textAlign: TextAlign.center),
                    ],
                  ],
                ),
              ),
              Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.only(top: 32, right: 32, left: 32),
                //              constraints: BoxConstraints.expand(),
                child: PasswordInputField(
                  key: ValueKey(_attempt),
                  controller: _controller,
                  labelText: loc.masterPasswordInputLabel,
                  autovalidateMode: _invalidPassword != null
                      ? AutovalidateMode.always
                      : AutovalidateMode.onUserInteraction,
                  validator: invalidPasswordValidator(
                    invalidValue: () => _invalidPassword,
                    message: loc.masterPasswordIncorrectValidator,
                  ),
                  onEditingComplete: () async {
                    FocusScope.of(context).unfocus();

                    await _tryUnlock();
                  },
                ),
              ),
              Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(right: 32, left: 32),
                child: TextButton.icon(
                  //                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  icon: Icon(
                    _keyFile == null ? AppIcons.openFile : AppIcons.edit,
                  ),
                  label: Text(
                    _keyFile == null
                        ? loc.useKeyFile
                        : path.basename(_keyFile!.displayName!),
                  ),
                  onPressed: () async {
                    _invalidPassword = null;
                    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
                      await _pickMobileKeyFile();
                    } else {
                      final file = await openFile();
                      if (file != null) {
                        setState(() {
                          _keyFile = KeyFileFile(file);
                        });
                      } else {
                        setState(() {
                          _keyFile = null;
                        });
                      }
                    }
                    // A key-file change can make the same password valid,
                    // including an empty field with a key file alone.
                    if (mounted) {
                      _formKey.currentState?.validate();
                    }
                  },
                ),
              ),
              ...(_biometricQuickUnlockSupported
                  ? [
                      CheckboxListTile(
                        value: _biometricQuickUnlockActivated,
                        dense: true,
                        title: Text(
                          loc.saveMasterPasswordBiometric,
                          textAlign: TextAlign.right,
                        ),
                        onChanged: (value) => setState(() {
                          _biometricQuickUnlockActivated = value;
                        }),
                      ),
                    ]
                  : []),
              Container(
                alignment: Alignment.centerRight,
                child: _loadingFile != null
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: AuthPassProgressIndicator(),
                      )
                    : LinkButton(
                        key: const ValueKey('continue'),
                        onPressed: () async {
                          await _tryUnlock();
                        },
                        child: Text(loc.dialogContinue),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _tryUnlock() async {
    if (_formKey.currentState!.validate()) {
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
          setState(() {
            _invalidPassword = pw;
            _formKey.currentState!.validate();
          });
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
        setState(() {
          _invalidPassword = pw;
          _formKey.currentState!.validate();
        });
      } on FileAlreadyOpenException catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        _logger.fine('File already open.', e, stackTrace);
        await _handleOpenError(
          analytics: analytics,
          result: TryUnlockResult.alreadyOpen,
          errorTitle: loc.errorOpenFileAlreadyOpenTitle,
          errorBody: loc.errorOpenFileAlreadyOpenBody(
            e.newFile.body.meta.databaseName.get()!,
            e.openFileSource.displayPath,
            e.newFileSource.displayPath,
          ),
          stopWatch: stopWatch,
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
          stopWatch: stopWatch,
        );
      } catch (e, stackTrace) {
        if (!mounted || attempt != _attempt) {
          return;
        }
        _logger.fine('Unable to open kdbx file. ', e, stackTrace);
        await _handleOpenError(
          analytics: analytics,
          result: TryUnlockResult.failure,
          errorTitle: loc.errorUnlockFileTitle,
          errorBody: loc.errorUnlockFileBody(e),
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
      routeAppend: 'errorOpenFile',
    );
  }
}
