import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/import/import_comparison.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/kdbx_comparison_list.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('import_comparison_screen');

/// Lets the user choose a file, and then what of it to add to the open [vault].
Future<void> importIntoOpenVault(
  BuildContext context,
  KdbxOpenedFile vault,
) async {
  if (AppNavigation.current?.hasUnsavedEdit?.call() == true) {
    // Saving that edit later would undo a part of the import.
    await DialogUtils.showSimpleAlertDialog(
      context,
      null,
      AppLocalizations.of(context).importPasswordsUnsavedEdit,
      routeAppend: 'importPasswordsUnsavedEdit',
    );
    return;
  }
  final kdbxBloc = context.read<KdbxBloc>();
  final navigator = Navigator.of(context, rootNavigator: true);
  final import = await navigator.push(
    ImportPasswordsScreen.route(review: false),
  );
  if (import == null ||
      !navigator.mounted ||
      !kdbxBloc.openedFilesKdbx.contains(vault.kdbxFile)) {
    return;
  }
  await navigator.push(
    ImportComparisonScreen.route(
      import,
      vault: vault,
      lockEpoch: kdbxBloc.lockEpoch,
    ),
  );
}

/// Shows what an import would change in an open vault, and imports what the
/// user selects. Nothing is changed before that.
///
/// Closes once the vault is closed or the app is locked.
class ImportComparisonScreen extends StatefulWidget {
  const ImportComparisonScreen({
    super.key,
    required this.import,
    required this.vault,
    required this.lockEpoch,
  });

  final PasswordImport import;
  final KdbxOpenedFile vault;

  /// The [KdbxBloc.lockEpoch] for which the entries may be shown.
  final int lockEpoch;

  static Route<void> route(
    PasswordImport import, {
    required KdbxOpenedFile vault,
    required int lockEpoch,
  }) => MaterialPageRoute(
    settings: const RouteSettings(name: '/importComparison'),
    builder: (context) => ImportComparisonScreen(
      import: import,
      vault: vault,
      lockEpoch: lockEpoch,
    ),
  );

  @override
  State<ImportComparisonScreen> createState() => _ImportComparisonScreenState();
}

class _ImportComparisonScreenState extends State<ImportComparisonScreen>
    with FutureTaskStateMixin {
  /// Null once the content was dropped.
  ImportComparison? _comparison;
  final _selected = <ObjectDifference>{};

  /// The selected entries are in the open vault, but maybe not saved yet.
  bool _isApplied = false;
  bool _isSaved = false;

  /// Saving failed before anything was imported.
  bool _hasFailed = false;

  /// The list is a new one, because the vault was changed since the first.
  bool _wasChanged = false;
  late final StreamSubscription<OpenedKdbxFiles> _openedFiles;
  AndroidCredentialLock? _lock;

  @override
  void initState() {
    super.initState();
    final kdbxBloc = context.read<KdbxBloc>();
    _openedFiles = kdbxBloc.openedFilesChanged.listen((files) {
      final isOpen = files.values.any(
        (opened) => identical(opened.kdbxFile, widget.vault.kdbxFile),
      );
      if (!isOpen) {
        _close();
      }
    });
    // With unsaved changes, a lock keeps the files and only covers the screen.
    _lock = context.read<AndroidCredentialLock?>()?..addListener(_close);
    if (kdbxBloc.lockEpoch == widget.lockEpoch) {
      _compare();
    } else {
      // Locked after the route was pushed, but before this could listen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _close();
        }
      });
    }
  }

  @override
  void dispose() {
    _lock?.removeListener(_close);
    _openedFiles.cancel();
    super.dispose();
  }

  void _close() {
    setState(() {
      _comparison = null;
      _selected.clear();
    });
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  void _compare() {
    final comparison = ImportComparison.of(
      widget.import.export,
      widget.vault.kdbxFile,
    );
    _comparison = comparison;
    _selected
      ..clear()
      ..addAll([
        for (final item in comparison.items) ...[
          if (!item.replaces) ...[
            item.difference,
          ],
        ],
      ]);
  }

  void _select(Iterable<ObjectDifference> differences, bool isSelected) =>
      setState(() {
        if (isSelected) {
          _selected.addAll(differences);
        } else {
          _selected.removeAll(differences.toSet());
        }
      });

  Future<void> _import() async {
    final comparison = _comparison;
    if (comparison == null || task != null) {
      return;
    }
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // A lock while saving removes this page, but not the file.
    final navigator = Navigator.of(context, rootNavigator: true);
    final items = [
      for (final item in comparison.items) ...[
        if (_selected.contains(item.difference)) ...[
          item,
        ],
      ],
    ];
    final isSaved = await asyncRunTask((progress) async {
      var saveAgain = true;
      while (saveAgain) {
        saveAgain = false;
        _hasFailed = false;
        try {
          return await _applyAndSave(comparison, items);
        } catch (error, stackTrace) {
          if (error is StorageException) {
            _logger.warning('Unable to save the import.', error, stackTrace);
          } else {
            _logger.severe('Unable to save the import.', error, stackTrace);
          }
          _hasFailed = !_isApplied;
          if (mounted) {
            saveAgain = await DialogUtils.showSaveError(
              context,
              error,
              change: _isApplied ? UnsavedChange.kept : UnsavedChange.undone,
            );
          } else {
            messenger.showSnackBar(
              SnackBar(content: Text(loc.errorWhileSavingTitle)),
            );
          }
        }
      }
      return false;
    }, label: loc.saving);
    if (isSaved != true) {
      return;
    }
    final leftOut = comparison.items.length - items.length;
    await DialogUtils.showUntilClosed(
      navigator,
      title: leftOut == 0
          ? loc.importPasswordsDoneTitle
          : loc.importPasswordsLeftOutTitle,
      text: [
        if (leftOut > 0) ...[
          loc.importPasswordsLeftOut(leftOut),
        ],
        loc.importPasswordsDoneOpenBody(
          items.length,
          widget.vault.fileSource.displayName,
          widget.import.fileName,
        ),
      ].join('\n\n'), // NON-NLS
      routeAppend: 'importPasswordsDone',
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Returns false if the vault was changed in the meantime.
  Future<bool> _applyAndSave(
    ImportComparison comparison,
    List<ImportItem> items,
  ) async {
    final kdbxBloc = context.read<KdbxBloc>();
    final file = widget.vault.kdbxFile;
    if (!_isApplied) {
      if (file.hasChangesToSave) {
        // Otherwise the history would not get what is replaced.
        await kdbxBloc.saveFile(file);
      }
      if (!mounted || _comparison == null) {
        // Locked, so the user does not see what happens any more.
        return false;
      }
      if (!comparison.isCurrent(items)) {
        setState(() {
          _wasChanged = true;
          _compare();
        });
        return false;
      }
      kdbxBloc.changeEntries(file, () => comparison.apply(items));
      setState(() {
        _isApplied = true;
        _wasChanged = false;
      });
    }
    await kdbxBloc.saveFile(file);
    _isSaved = true;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final comparison = _comparison;
    return ProgressOverlay(
      task: task,
      child: Scaffold(
        appBar: AppBar(title: Text(loc.importPasswordsTitle)),
        body: comparison == null
            ? null
            : SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: comparison.items.isEmpty
                        ? _nothingNew(loc, comparison)
                        : _differences(loc, comparison),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _nothingNew(AppLocalizations loc, ImportComparison comparison) =>
      ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          Text(
            loc.importPasswordsNothingNewTitle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(_unchanged(loc, comparison)),
          const SizedBox(height: 16),
          ImportNote(
            icon: AppIcons.unprotect,
            text: loc.importPasswordsDelete(widget.import.fileName),
          ),
        ],
      );

  String _unchanged(AppLocalizations loc, ImportComparison comparison) =>
      loc.importPasswordsUnchanged(
        comparison.unchanged,
        widget.import.fileName,
        widget.vault.fileSource.displayName,
      );

  Widget _differences(AppLocalizations loc, ImportComparison comparison) {
    final isChanging = comparison.items.any((item) => !item.isNew);
    final names = {
      for (final item in comparison.items) ...{
        // Something else is only added, whatever it is called.
        if (item.replaces) ...{
          item.difference: item.otherName,
        },
      },
    };
    final problem = _hasFailed
        ? loc.importPasswordsNotImported
        : _wasChanged
        ? loc.importPasswordsVaultChanged
        : _isApplied && !_isSaved
        ? loc.importPasswordsNotSaved
        : null;
    final replacing = comparison.items.where((item) => item.replaces).length;
    final unreadable = widget.import.export.unreadableCodes;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                sliver: SliverList.list(
                  children: [
                    if (comparison.unchanged > 0) ...[
                      Text(_unchanged(loc, comparison)),
                      const SizedBox(height: 16),
                    ],
                    if (isChanging) ...[
                      ImportNote(
                        icon: AppIcons.info,
                        text: [
                          loc.importPasswordsMatching,
                          comparison.keepsHistory
                              ? loc.importPasswordsHistory
                              : loc.importPasswordsNoHistory,
                        ].join(' '), // NON-NLS
                      ),
                    ],
                    if (replacing > 0) ...[
                      const SizedBox(height: 16),
                      ImportNote(
                        icon: AppIcons.warning,
                        text: loc.importPasswordsReplaces(replacing),
                      ),
                    ],
                    if (unreadable > 0) ...[
                      const SizedBox(height: 16),
                      ImportNote(
                        icon: AppIcons.warning,
                        text: loc.importPasswordsUnreadableCodes(unreadable),
                      ),
                    ],
                  ],
                ),
              ),
              SliverKdbxComparison(
                // Another comparison starts again.
                key: ObjectKey(comparison),
                comparison: comparison.differences,
                selection: ComparisonSelection(
                  selected: _selected,
                  onChanged: _isApplied || task != null ? null : _select,
                  remark: (difference) => switch (names[difference]) {
                    final name? => loc.importPasswordsInFile(name),
                    null => null,
                  },
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 16,
            children: [
              if (problem != null && task == null) ...[
                Semantics(
                  liveRegion: true,
                  child: ImportNote(
                    icon: AppIcons.error,
                    text: problem,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              // Also makes the column as wide as the list.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: PrimaryButton(
                  large: false,
                  onPressed: _selected.isEmpty || task != null ? null : _import,
                  child: Text(
                    _isApplied
                        ? loc.saveButtonLabel
                        : loc.importPasswordsImport(_selected.length),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
