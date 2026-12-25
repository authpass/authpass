import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/master_password_change.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/compare_databases.dart';
import 'package:authpass/ui/widgets/kdbx4_upgrade_dialog.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/logging_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('manage_file');

class ManageFileScreen extends StatefulWidget {
  const ManageFileScreen({super.key, required this.fileSource});

  final FileSource fileSource;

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
    handleSubscription(
      kdbxBloc.openedFilesChanged.listen((event) {
        setState(() {
          final newFile = kdbxBloc.fileForFileSource(widget.fileSource);
          if (newFile != null) {
            _currentFileSource = newFile.fileSource;
          }
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_currentFileSource!.displayName),
      ),
      body: ManageFile(
        fileSource: _currentFileSource!,
        onFileSourceChanged: (fileSource) {
          // The user can leave while the database is being saved.
          if (!mounted) {
            return;
          }
          setState(() {
            _currentFileSource = fileSource;
          });
        },
      ),
    );
  }
}

class ManageFile extends StatefulWidget {
  const ManageFile({
    super.key,
    required this.fileSource,
    required this.onFileSourceChanged,
  });

  final FileSource fileSource;
  final void Function(FileSource newFileSource) onFileSourceChanged;

  @override
  _ManageFileState createState() => _ManageFileState();
}

class _ManageFileState extends State<ManageFile> with FutureTaskStateMixin {
  late KdbxBloc _kdbxBloc;
  KdbxOpenedFile? _file;

  @override
  void initState() {
    super.initState();
  }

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
    //    _databaseName.text = _file.kdbxFile.body.meta.databaseName.get();
  }

  @override
  Widget build(BuildContext context) {
    _logger.finest('Is rebuilding with color ${_file!.openedFile.color}');
    final databaseName = _file!.kdbxFile.body.meta.databaseName.get()!;
    final loc = AppLocalizations.of(context);
    final env = Provider.of<Env>(context);
    // Where the system asks AuthPass. Chrome asks the running app instead.
    final system =
        AuthPassPlatform.isIOS ||
        _kdbxBloc.macAutofill != null ||
        AndroidPopupSession.isLauncher;
    final chrome = BrowserSettings.available(context);
    return ProgressOverlay(
      task: task,
      child: Center(
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(16),
            constraints: const BoxConstraints(maxWidth: 320),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  title: Text(databaseName),
                  trailing: const Icon(AppIcons.edit),
                  onTap: () async {
                    final newName = await SimplePromptDialog(
                      title: loc.databaseRenameInputLabel,
                      initialValue: databaseName,
                    ).show(context);
                    if (newName == null) {
                      _logger.fine('changing database name was canceled.');
                      return;
                    }
                    setState(() {
                      _file!.kdbxFile.body.meta.databaseName.set(newName);
                    });
                    await asyncRunTask((progress) async {
                      await Future<void>.delayed(
                        const Duration(milliseconds: 100),
                      );
                      await _kdbxBloc.saveAs(
                        _file!,
                        _file!.fileSource.copyWithDatabaseName(newName),
                      );
                    }, label: loc.saving);
                  },
                ),
                ListTile(
                  title: Text(loc.databasePath),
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
                  title: Text(loc.databaseColor),
                  subtitle: Text(loc.databaseColorChoose),
                  trailing: CircleColor(
                    color: _file!.openedFile.color,
                    circleSize: 24,
                  ),
                  onTap: () async {
                    final newColor = await ColorPickerDialog(
                      initialColor: _file!.openedFile.color,
                    ).show(context);
                    _logger.fine('Selected color $newColor');
                    _file = await _kdbxBloc.updateOpenedFile(
                      _file!,
                      (b) => b.colorCode = newColor?.toARGB32(),
                    );
                    setState(() {});
                  },
                ),
                if (system || chrome) ...[
                  // The AutoFill page has the same switch.
                  StreamBuilder<void>(
                    stream: _kdbxBloc.openedFilesChanged,
                    builder: (context, _) =>
                        _autofillSwitch(system: system, chrome: chrome),
                  ),
                ],
                ListTile(
                  title: Text(loc.databaseKdbxVersion),
                  subtitle: Text(
                    _file!.kdbxFile.header.version.toString() +
                        nonNls(' (${_debugKdfType(_file!.kdbxFile)})'),
                  ),
                  trailing: _file!.kdbxFile.header.version < KdbxVersion.V4
                      ? IconButton(
                          icon: const Icon(AppIcons.upgrade),
                          tooltip: loc.databaseKdbxUpgradeVersion(
                            KdbxVersion.V4,
                          ),
                          onPressed: task == null ? _upgradeToKdbx4 : null,
                        )
                      : null,
                ),
                ListTile(
                  title: Text(loc.compareDatabasesAction),
                  subtitle: Text(loc.compareDatabasesActionSubtitle),
                  trailing: const Icon(AppIcons.compare),
                  onTap: task == null ? _compare : null,
                ),
                OverflowBar(
                  // mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TextButton.icon(
                      icon: const Icon(AppIcons.refresh),
                      label: Text(loc.databaseReload),
                      onPressed: asyncTaskCallback((progress) async {
                        final appender = MemoryAppender()
                          ..attachToLogger(Logger.root);
                        var lastStatus = ReloadStatus.error;
                        try {
                          await for (final status in _kdbxBloc.reload(_file!)) {
                            lastStatus = status;
                            progress.progressLabel = loc.progressStatus(status);
                          }
                        } catch (e, stackTrace) {
                          lastStatus = ReloadStatus.error;
                          _logger.severe('Error during merge.', e, stackTrace);
                        } finally {
                          // make sure logs are processed
                          await Future<void>.delayed(
                            const Duration(milliseconds: 100),
                          );
                          // final log = appender.log.toString();
                          await appender.dispose();
                          // ignore: use_build_context_synchronously
                          if (context.mounted) {
                            await LogViewerDialog(
                              title: loc.finishedMerge(lastStatus),
                              log: appender.log,
                            ).open(context);
                          }
                        }
                      }),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MasterPasswordChangeScreen.route(
                            fileSource: widget.fileSource,
                          ),
                        );
                      },
                      icon: const Icon(AppIcons.lock),
                      label: Text(loc.changeMasterPasswordActionLabel),
                    ),
                    TextButton(
                      onPressed: () async {
                        await _kdbxBloc.close(_file!.kdbxFile);
                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                      child: Text(loc.closeAndLockFile),
                    ),
                    if (env.isDebug) ...[
                      TextButton(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(
                              text: _file!.kdbxFile.body.toXml().toXmlString(
                                pretty: true,
                              ),
                            ),
                          );
                        },
                        child: Text(
                          nonNls(
                            'DEBUG: Copy XML (${_file!.kdbxFile.dirtyObjects.length} dirty)',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _compare() => compareWithAnotherDatabase(
    context,
    kdbxBloc: _kdbxBloc,
    file: _file!,
    runWithProgress: (task, label) =>
        asyncRunTask((progress) => task(), label: label),
  );

  Widget _autofillSwitch({required bool system, required bool chrome}) {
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
    } on AutofillRevocationException {
      if (mounted) {
        await DialogUtils.showAutofillRevocationError(context);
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

  @NonNls
  String _debugKdfType(KdbxFile file) {
    final cipher = file.header.cipher;
    final cipherName = cipher.toString().split('.').last;
    final innerEncryption = file.header.innerRandomStreamEncryption
        .toString()
        .split('.')
        .last;
    var ret = 'Cipher: $cipherName, Inner: $innerEncryption';
    if (file.header.version < KdbxVersion.V4) {
      return '$ret, Kdf: AES, rounds: ${file.header.v3KdfTransformRounds}';
    } else {
      // kdbx 4
      final kdf = file.header.readKdfParameters;
      final kdfType = KeyEncrypterKdf.kdfTypeFor(kdf);
      switch (kdfType) {
        case KdfType.Aes:
          ret += ', Kdf: AES, rounds: ${KdfField.rounds.read(kdf)}';
          break;
        case KdfType.Argon2:
          final p = KdfField.parallelism.read(kdf);
          final m = KdfField.memory.read(kdf);
          final i = KdfField.iterations.read(kdf);
          ret += ', Kdf: Argon2, parallelism: $p, memory: $m, iterations: $i';
          break;
      }
    }
    return ret;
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
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final storageName = widget.fileSource.storageName(loc);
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

class CircleColor extends StatelessWidget {
  const CircleColor({
    super.key,
    this.color,
    this.elevation,
    this.circleSize,
  });

  static const double _kColorElevation = 4.0;
  final Color? color;
  final double? elevation;
  final double? circleSize;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: elevation ?? _kColorElevation,
      shape: const CircleBorder(),
      child: CircleAvatar(
        radius: circleSize! / 2,
        backgroundColor: color,
        child: null,
      ),
    );
  }
}

class ColorPickerDialog extends StatefulWidget {
  const ColorPickerDialog({super.key, this.initialColor});

  final Color? initialColor;

  Future<Color?> show(BuildContext context) =>
      showDialog<Color>(context: context, builder: (context) => this);

  @override
  _ColorPickerDialogState createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  Color? _selectedColor;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(ColorPickerDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialColor != widget.initialColor) {
      _init();
    }
  }

  void _init() {
    _selectedColor =
        AuthPassTheme.defaultFileColors.firstWhereOrNull(
          (color) => color.toARGB32() == widget.initialColor?.toARGB32(),
        ) ??
        widget.initialColor;
  }

  @override
  Widget build(BuildContext context) {
    _logger.finest('selectedColor:$_selectedColor');
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      contentPadding: const EdgeInsets.all(6.0),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            BlockPicker(
              availableColors: AuthPassTheme.defaultFileColors,
              pickerColor: _selectedColor ?? Colors.white,
              onColorChanged: (color) {
                setState(() {
                  _selectedColor = color;
                });
              },
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop(_selectedColor);
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}
