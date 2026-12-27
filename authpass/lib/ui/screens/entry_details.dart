// FIXME need to fix this lint
// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:io' as io;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/entry_field_draft.dart';
import 'package:authpass/ui/screens/barcodescan_screen.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/entry_actions.dart';
import 'package:authpass/ui/screens/entry_code.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/entry_totp.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/hud.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/duplicate_uuid_repair.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/otp_migration.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:authpass/utils/theme_utils.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:authpass_totp/totp.dart';
import 'package:collection/collection.dart' show IterableExtension;
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:open_file/open_file.dart';
import 'package:otpauth_migration/otpauth_migration.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:tuple/tuple.dart';

final _logger = Logger('entry_details');

class EntryDetailsScreen extends StatefulWidget {
  const EntryDetailsScreen({super.key, required this.entry});

  static Route<void> route({
    required KdbxEntry entry,
    Key? key,
  }) => MaterialPageRoute(
    settings: const RouteSettings(name: '/entry'),
    builder: (context) => EntryDetailsScreen(
      key: key,
      entry: entry,
    ),
  );

  static Future<bool> confirmDiscard(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.unsavedChangesWarningTitle,
        content: loc.unsavedChangesWarningBody,
        positiveButtonText: loc.unsavedChangesDiscardActionLabel,
      ),
    );
  }

  /// Whether leaving the screen with [key] would lose an edit.
  static bool hasUnsavedEdit(GlobalKey? key) {
    final state = key?.currentState;
    return state is _EntryDetailsScreenState && state.isFormDirty;
  }

  final KdbxEntry entry;

  @override
  _EntryDetailsScreenState createState() => _EntryDetailsScreenState();
}

class _EntryDetailsScreenState extends State<EntryDetailsScreen>
    with
        TaskStateMixin<EntryDetailsScreen>,
        StreamSubscriberMixin<EntryDetailsScreen>,
        KdbxObjectSavableStateMixin<EntryDetailsScreen> {
  @override
  KdbxFile get file => widget.entry.file;

  @override
  KdbxEntry get kdbxObject => widget.entry;
  @override
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();
  var entryDetailsKey = GlobalKey<_EntryDetailsState>();
  Object? _displayedRevision;
  late EntryFieldDraft _fields;
  EntryViewModel? entryViewModel;
  KdbxBloc? _kdbxBloc;

  /// Whether the form is shown instead of the entry.
  bool _editing = false;

  /// An entry which was just added and never saved. There is nothing to go
  /// back to when its form is canceled.
  bool _isNew = false;

  @override
  String? saveForm(FormState form) {
    // A merge can unlink the entry or an ancestor without changing any
    // string fields. Writing to that object would silently lose the edits.
    if (!_fields.isAttached) {
      return AppLocalizations.of(context).entryDeletedElsewhere;
    }
    form.save();
    if (!_fields.commit()) {
      return AppLocalizations.of(context).entryFieldConflict;
    }
    entryDetailsKey.currentState?._applyIcon();
    _editing = false;
    _isNew = false;
    return null;
  }

  void _createDraft() {
    _fields = EntryFieldDraft(widget.entry, onChanged: onFormChanged);
    entryDetailsKey = GlobalKey<_EntryDetailsState>();
  }

  void _startEditing() {
    if (!_editing) {
      setState(() {
        _createDraft();
        _editing = true;
      });
    }
  }

  /// Goes back from the form to the entry.
  Future<void> _stopEditing() async {
    if (isFormDirty && !await EntryDetailsScreen.confirmDiscard(context)) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (_isNew) {
      // Turning the device can have moved this to another navigator.
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      discardFormChanges();
      _createDraft();
      _editing = false;
    });
  }

  /// Deliberately held here rather than in [StreamSubscriberMixin]'s bag.
  ///
  /// That bag is shared with [KdbxObjectSavableStateMixin], whose
  /// `_registerListener` cancels *all* of it and then re-registers only its
  /// own listener - and it runs on every `didUpdateWidget`, which an ancestor
  /// rebuild is enough to cause. This subscription would be cancelled for
  /// good, and [didChangeDependencies] only subscribes while
  /// [_dirtyObjects] is null, so nothing would ever restore it. The screen
  /// then stopped reacting to anything in the file: an attachment added or
  /// removed, the title and group in the header, an entry a sync brought in.
  StreamSubscription<void>? _dirtyObjects;

  @override
  void dispose() {
    _dirtyObjects?.cancel();
    // An entry which was just created with the add button, but never edited,
    // is not worth keeping. Before `super.dispose()`, which ends this state:
    // afterwards it is defunct, and reading `widget` from it is not something
    // the framework promises to keep working.
    final kdbxBloc = _kdbxBloc;
    if (kdbxBloc != null) {
      if (kdbxBloc.openedFilesKdbx.contains(widget.entry.file)) {
        kdbxBloc.discardUntouchedNewEntry(widget.entry);
      } else {
        // The file was closed or replaced while the entry was open.
        kdbxBloc.forgetNewEntry(widget.entry);
      }
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_kdbxBloc == null) {
      _isNew = context.read<KdbxBloc>().isNewEntry(widget.entry);
      _editing = _isNew;
    }
    _kdbxBloc = context.watch<KdbxBloc>();
    // Reload publishes the accepted file through KdbxBloc even when the
    // merge does not produce a new dirty-object notification.
    _refreshEntry();
    _dirtyObjects ??= file.dirtyObjectsChanged.listen((event) {
      setState(_refreshEntry);
    });
  }

  void _refreshEntry() {
    final bloc = _kdbxBloc!;
    final revision = bloc.backgroundRevision(file);
    if (entryViewModel == null ||
        (!isFormDirty && !identical(revision, _displayedRevision))) {
      // Rebuild clean controllers and undo stacks together. A draft held
      // across a deletion stays available for copying or discarding.
      _createDraft();
      _displayedRevision = revision;
    }
    // The same provider also reports vault closure. Its file source can
    // already be gone while the editor route is still being disposed.
    if (entryViewModel == null ||
        (_fields.isAttached && bloc.openedFilesKdbx.contains(file))) {
      entryViewModel = EntryViewModel(widget.entry, bloc);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entry.isRemovedByMerge && !isFormDirty) {
      return removedObjectScreen(
        AppLocalizations.of(context).entryDeletedElsewhere,
      );
    }
    final env = Provider.of<Env>(context);
    final vm = entryViewModel!;
    // final vm = EntryViewModel(widget.entry, context.watch<KdbxBloc>());
    final entry = widget.entry;
    final loc = AppLocalizations.of(context);
    final analytics = context.watch<Analytics>();
    if (_editing) {
      return _buildForm(vm);
    }
    return Scaffold(
      appBar: AppBar(
        actions: <Widget>[
          // After moving the entry, for example, or if saving did not work.
          // The star saves by itself.
          if ((isDirty || entry.isDirty) && task == null) ...[
            IconButton(
              icon: const Icon(AppIcons.save),
              tooltip: loc.saveButtonLabel,
              onPressed: saveCallback,
            ),
          ],
          if (_fields.isAttached && !entry.isInRecycleBin()) ...[
            _favoriteButton(loc),
          ],
          TextButton.icon(
            icon: const Icon(AppIcons.edit),
            label: Text(loc.editAction),
            onPressed: _startEditing,
          ),
          PopupMenuButton<VoidCallback>(
            key: const ValueKey('appBarOverflowMenu'),
            icon: const Icon(AppIcons.more),
            enabled: _fields.isAttached || env.isDebug,
            onSelected: (action) => action(),
            itemBuilder: (context) => [
              if (_fields.isAttached && entry.isInRecycleBin()) ...[
                PopupMenuItem(
                  value: () async {
                    final e = entry;
                    final result = await DialogUtils.showConfirmDialog(
                      context: context,
                      params: ConfirmDialogParams(
                        content: loc.permanentlyDeleteEntryConfirm(
                          e.label ?? CharConstants.empty,
                        ),
                      ),
                    );
                    if (!result) {
                      analytics.events.trackPermanentlyDeleteEntryCancel();
                      return;
                    }
                    subscriptions.cancelSubscriptions();
                    final scaffoldManager = ScaffoldMessenger.of(context);
                    Navigator.of(context).pop();
                    entry.file.deletePermanently(entry);
                    analytics.events.trackPermanentlyDeleteEntry();
                    scaffoldManager.showSnackBar(
                      SnackBar(
                        content: Text(loc.permanentlyDeletedEntrySnackBar),
                      ),
                    );
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.deleteForever),
                    title: Text(loc.deletePermanentlyAction),
                  ),
                ),
                PopupMenuItem(
                  value: () async {
                    final previousParent = entry.previousParentGroup.get()?.let(
                      (that) => entry.file.findGroupByUuid(that),
                    );
                    await moveEntryToGroup(
                      this.context,
                      entry,
                      toGroup:
                          previousParent == null ||
                              previousParent.isInRecycleBin() ||
                              previousParent == entry.file.recycleBin
                          ? null
                          : previousParent,
                    );
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.restore),
                    title: Text(loc.restoreFromRecycleBinAction),
                  ),
                ),
              ] else if (_fields.isAttached) ...[
                PopupMenuItem(
                  value: () => moveEntryToGroup(this.context, entry),
                  child: ListTile(
                    leading: const Icon(AppIcons.folder),
                    title: Text(loc.entryMoveToGroup),
                  ),
                ),
                PopupMenuItem(
                  value: () {
                    final oldGroup = entry.parent;
                    try {
                      entry.file.deleteEntry(entry);
                    } on KdbxDuplicateUuidException catch (e, stackTrace) {
                      // The recycle bin already holds another entry with this
                      // uuid, so the move was refused before it changed
                      // anything - this database needs repairing first.
                      _logger.warning(
                        'Unable to delete ${entry.uuid}',
                        e,
                        stackTrace,
                      );
                      offerDuplicateUuidRepairForFile(context, entry.file);
                      return;
                    }
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(loc.deletedEntry),
                        action: SnackBarAction(
                          label: loc.undoButtonLabel,
                          onPressed: () {
                            try {
                              entry.file.move(entry, oldGroup!);
                            } on KdbxDuplicateUuidException catch (e, trace) {
                              _logger.warning(
                                'Unable to undo deleting ${entry.uuid}',
                                e,
                                trace,
                              );
                              offerDuplicateUuidRepairForFile(
                                context,
                                entry.file,
                              );
                            }
                          },
                        ),
                      ),
                    );
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.delete),
                    title: Text(loc.deleteAction),
                  ),
                ),
              ],
              ...?!env.isDebug
                  ? null
                  : [
                      PopupMenuItem(
                        value: () {
                          copySecret(entry.toXml().toXmlString(pretty: true));
                        },
                        child: ListTile(
                          leading: const Icon(AppIcons.bug),
                          title: Text(nonNls('Debug: Copy XML')),
                        ),
                      ),
                    ],
            ],
          ),
        ],
      ),
      body: Form(
        // Saving goes through it, also when only the entry changed.
        key: formKey,
        child: EntryView(vm: vm, onEdit: _startEditing),
      ),
    );
  }

  Widget _favoriteButton(AppLocalizations loc) {
    final entry = widget.entry;
    final isFavorite = entry.isFavorite;
    final colors = Theme.of(context).colorScheme;
    final color = isFavorite ? colors.primary : colors.onSurfaceVariant;
    final save = saveCallback;
    return IconButton(
      icon: Icon(AppIcons.favorite, fill: isFavorite ? 1 : 0),
      color: color,
      // It keeps its color while the vault is saved.
      disabledColor: color,
      tooltip: isFavorite ? loc.favoriteRemove : loc.favoriteAdd,
      onPressed: save == null
          ? null
          : () {
              final source = _kdbxBloc!.fileForKdbxFile(file).fileSource;
              if (source.supportsWrite) {
                entry.setFavorite(!isFavorite);
              }
              // Otherwise this only says that the vault can't be changed.
              save();
            },
    );
  }

  Widget _buildForm(EntryViewModel vm) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(AppIcons.close),
          tooltip: loc.cancel,
          onPressed: _stopEditing,
        ),
        title: Text(_isNew ? loc.entryNewTitle : loc.entryEditTitle),
        actions: [
          FilledButton.icon(
            icon: const Icon(AppIcons.save),
            label: Text(loc.saveButtonLabel),
            onPressed: isDirty || widget.entry.isDirty ? saveCallback : null,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: PopScope(
        canPop: _isNew && !isFormDirty,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) {
            _stopEditing();
          }
        },
        child: Form(
          key: formKey,
          onChanged: onFormChanged,
          child: EntryDetails(
            key: entryDetailsKey,
            entry: vm,
            fields: _fields,
          ),
        ),
      ),
    );
  }
}

mixin KdbxObjectSavableStateMixin<T extends StatefulWidget>
    on State<T>, TaskStateMixin<T>, StreamSubscriberMixin<T> {
  GlobalKey<FormState> get formKey;

  KdbxFile get file;

  bool _isObjectDirty = false;

  bool get isDirty => _isObjectDirty || isFormDirty;
  bool get isFormDirty => _releaseRefresh != null;
  VoidCallback? _releaseRefresh;

  KdbxObject get kdbxObject;

  void onFormChanged() {
    if (!isFormDirty) {
      final release = context.read<KdbxBloc>().holdBackgroundRefresh(file);
      setState(() => _releaseRefresh = release);
    }
  }

  /// Forgets that the form was changed. The caller replaces its fields.
  @protected
  void discardFormChanges() {
    _releaseRefresh?.call();
    _releaseRefresh = null;
  }

  @override
  void dispose() {
    _releaseRefresh?.call();
    super.dispose();
  }

  /// Retire this exact editor even if another route is above it.
  Widget removedObjectScreen(String message) {
    final route = ModalRoute.of(context);
    if (route != null && !route.isFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route.isActive && kdbxObject.isRemovedByMerge) {
          route.navigator?.removeRoute(route);
        }
      });
    }
    return Scaffold(
      appBar: AppBar(),
      body: Center(child: Text(message)),
    );
  }

  @override
  void initState() {
    super.initState();
    _registerListener();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _registerListener();
  }

  void _registerListener() {
    subscriptions.cancelSubscriptions();
    handleSubscription(
      kdbxObject.changes.listen((change) {
        _logger.finer(
          '_isObjectDirty = ${change.isDirty} (before: $_isObjectDirty / formDirty: $isFormDirty',
        );
        setState(() {
          _isObjectDirty = change.isDirty;
        });
      }),
    );
  }

  /// Returns a localized error if the form must stay open with its edits.
  @protected
  String? saveForm(FormState form) {
    form.save();
    return null;
  }

  @protected
  VoidCallback? get saveCallback => asyncTaskCallback(() async {
    final loc = AppLocalizations.of(context);
    final form = formKey.currentState;
    if (form == null) {
      return;
    }
    if (form.validate()) {
      final kdbxBloc = Provider.of<KdbxBloc>(context, listen: false);
      if (kdbxBloc.fileForKdbxFile(file).fileSource.supportsWrite) {
        final error = saveForm(form);
        if (error != null) {
          await DialogUtils.showSimpleAlertDialog(
            context,
            loc.errorWhileSavingTitle,
            error,
            routeAppend: 'entryFieldConflict',
          );
          return;
        }
        _releaseRefresh?.call();
        setState(() => _releaseRefresh = null);
        var saveAgain = true;
        while (saveAgain) {
          saveAgain = false;
          try {
            await kdbxBloc.saveFile(file);
          } catch (e, stackTrace) {
            final isExpected =
                e is StorageException || e is NotEnoughMemoryException;
            _logger.log(
              isExpected ? Level.WARNING : Level.SEVERE,
              'Error while saving database.',
              e,
              stackTrace,
            );
            if (!mounted) {
              rethrow;
            }
            saveAgain = await DialogUtils.showSaveError(context, e);
            if (!isExpected) {
              rethrow;
            }
          }
        }
      } else {
        await DialogUtils.showSimpleAlertDialog(
          context,
          null,
          loc.databaseDoesNotSupportSaving,
          routeAppend: 'databaseNoSupportSaving',
        );
      }
    }
  });
}

enum FieldType {
  string,
  otp,
}

class EntryDetails extends StatefulWidget {
  const EntryDetails({
    super.key,
    required this.entry,
    required this.fields,
  });

  final EntryViewModel entry;
  final EntryFieldDraft fields;

  @override
  _EntryDetailsState createState() => _EntryDetailsState();
}

class _EntryDetailsState extends State<EntryDetails> {
  List<Tuple3<GlobalKey<_EntryFieldState>, KdbxKey, CommonField?>>? _fieldKeys;

  /// Unsaved edits of hidden protected fields, shared with the fields.
  final Map<KdbxKey, String> _pendingEdits = {};

  SelectedIcon? _pendingIcon;

  // Apply only explicit icon edits, after all string fields pass validation.
  void _applyIcon() {
    final entry = widget.entry.entry;
    _pendingIcon?.when(
      predefined: (predefined) {
        entry.customIcon = null;
        entry.icon.set(predefined);
      },
      custom: (custom) {
        entry.customIcon = custom;
      },
    );
    _pendingIcon = null;
  }

  IntentActionRegistration? _shortcutRegistration;

  @override
  void dispose() {
    _shortcutRegistration?.dispose();
    super.dispose();
  }

  void _initShortcutListener(
    KeyboardShortcutEvents events,
    CommonFields commonFields,
  ) {
    _shortcutRegistration?.dispose();
    _shortcutRegistration = events.registerActions({
      CopyPasswordIntent: CallbackAction(
        onInvoke: (_) {
          final context = FocusManager.instance.primaryFocus?.context;
          if (context != null) {
            _logger.fine('context: $context');
            if (copySelectedText(this.context)) {
              return;
            }

            final entryFieldState = context
                .findAncestorStateOfType<_EntryFieldState>();
            if (entryFieldState != null) {
              entryFieldState.copyValue();
              return;
            }
          }

          _copyField(commonFields.password);
          return null;
        },
      ),
      CopyUsernameIntent: CallbackAction(
        onInvoke: (_) {
          _copyField(commonFields.userName);
          return null;
        },
      ),
      CopyTotpIntent: CallbackAction(
        onInvoke: (_) {
          _copyField(commonFields.preferredTotp(widget.fields));
          return null;
        },
      ),
      OpenUrlIntent: CallbackAction(
        onInvoke: (_) {
          _fieldStateFor(commonFields.url)?.openUrl();
          return null;
        },
      ),
      CopyUrlIntent: CallbackAction(
        onInvoke: (_) {
          _fieldStateFor(commonFields.url)?.copyValue();
          return null;
        },
      ),
      // DismissIntent: CallbackAction(onInvoke: (_) {
      //   FocusManager.instance.primaryFocus?.unfocus();
      // }),
      // CancelSearchFilterIntent: CallbackAction(onInvoke: (_) {
      // final primaryFocus = FocusManager.instance.primaryFocus;
      // if (primaryFocus)
      //     ?.unfocus();
      //   }),
    });
  }

  _EntryFieldState? _fieldStateFor(CommonField commonField) =>
      _stateForKey(commonField.key);

  _EntryFieldState? _stateForKey(KdbxKey key) =>
      _fieldKeys!.firstWhereOrNull((f) => f.item2 == key)?.item1.currentState;

  Future<void> _copyField(CommonField commonField) async {
    if (await _copyFieldValue(commonField) || !mounted) {
      return;
    }
    // A malformed token already displays an inline error.
    if (KdbxTotp.fields.contains(commonField.key) &&
        KdbxTotp.hasValue(widget.fields.getString(commonField.key))) {
      return;
    }
    final loc = AppLocalizations.of(context);
    context.showSnackBar(loc.copiedFieldEmpty(commonField.displayName));
  }

  Future<bool> _copyFieldValue(CommonField commonField) async {
    final field = _fieldStateFor(commonField);
    if (field != null) {
      return field.copyValue();
    }
    // The raw field fallback below would copy the seed instead of a code.
    if (KdbxTotp.fields.contains(commonField.key)) {
      return false;
    }
    final loc = AppLocalizations.of(context);
    final value = widget.fields.getString(commonField.key);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (value == null || value.getText() == null) {
      return false;
    }
    await copyText(
      value.getText() ?? CharConstants.empty,
      isSecret: context.read<CommonFields>().isSecret(commonField.key, value),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(loc.copiedFieldToClipboard(commonField.displayName)),
      ),
    );
    return true;
  }

  /// Whether [key] takes part in manual reordering: a visible custom
  /// field. Common and TOTP fields keep their fixed places, and passkey
  /// fields have no row here to move.
  bool _isMovableField(KdbxKey key, CommonFields commonFields) =>
      !commonFields.isCommon(key) &&
      !commonFields.isTotp(key) &&
      key != commonFields.otpAuthCompat1Settings.key &&
      !KdbxPasskey.isField(key);

  void _initFields(CommonFields commonFields) {
    final fields = widget.fields;
    // Passkeys have their own read-only row, so that the private key cannot
    // be shown, copied or edited here.
    final nonCommonKeys = fields.keys.where(
      (key) => !commonFields.isCommon(key) && !KdbxPasskey.isField(key),
    );
    final oldKeys = _fieldKeys == null
        ? <KdbxKey, GlobalKey<_EntryFieldState>>{}
        : Map.fromEntries(_fieldKeys!.map((e) => MapEntry(e.item2, e.item1)));
    _fieldKeys = commonFields.fields
        .where(
          (f) => f.showByDefault || !fields.getString(f.key).isNullOrEmpty(),
        )
        .map(
          (f) => Tuple3<GlobalKey<_EntryFieldState>, KdbxKey, CommonField?>(
            oldKeys[f.key] ?? GlobalKey<_EntryFieldState>(),
            f.key,
            f,
          ),
        )
        .followedBy(
          nonCommonKeys.map(
            (key) => Tuple3(
              oldKeys[key] ?? GlobalKey<_EntryFieldState>(),
              key,
              null,
            ),
          ),
        )
        .toList();
  }

  /// Gives the fields of [keys] a new state, because the value at each of
  /// them was renamed away, deleted or replaced by a rename.
  ///
  /// A field's state - its text field and the text's undo history, whether
  /// it is obscured - was set up from the value it showed, so it must not
  /// outlive that value. Without a new state, a default field which is listed
  /// again under the same key would keep the old value's text, and write it
  /// back when the form is saved (#460).
  void _rebuildFields(Set<KdbxKey> keys) {
    setState(() {
      _fieldKeys!.removeWhere((f) => keys.contains(f.item2));
      _initFields(Provider.of<CommonFields>(context, listen: false));
    });
  }

  /// Drops every passkey field from the draft. Like a deleted field, the
  /// passkey stays in the entry until the form is saved.
  ///
  /// This includes fields the entry does not have. If another device adds one
  /// before that, saving reports a conflict instead of leaving it behind.
  void _removePasskey() {
    setState(() => KdbxPasskey.fields.forEach(widget.fields.removeString));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _logger.info('_EntryDetailsState.didChangeDependencies');
    if (_fieldKeys == null) {
      _initFields(Provider.of<CommonFields>(context));
      _initShortcutListener(
        Provider.of<KeyboardShortcutEvents>(context),
        Provider.of<CommonFields>(context),
      );
    }
  }

  @override
  void didUpdateWidget(EntryDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    _logger.fine('_EntryDetailsState.didUpdateWidget');
    if (oldWidget.entry != widget.entry) {
      _logger.info('_EntryDetailsState: widget.entry changed.');
      // The screen creates a new view model whenever the file reports a
      // change, so only a different underlying entry drops the edits.
      if (oldWidget.entry.entry != widget.entry.entry) {
        _pendingEdits.clear();
      } else if (widget.fields.isAttached) {
        final refreshed = widget.fields.refresh(
          hasPendingEdit: (key) =>
              _pendingEdits.containsKey(key) ||
              _stateForKey(key)?._unsavedEdit != null,
        );
        // A bare seed can live in any TOTP field and uses the shared settings.
        if (refreshed.contains(KdbxTotp.settings)) {
          refreshed.addAll(KdbxTotp.fields);
        }
        _fieldKeys!.removeWhere((f) => refreshed.contains(f.item2));
      }
      _initFields(Provider.of<CommonFields>(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final commonFields = Provider.of<CommonFields>(context);
    final kdbxBloc = context.watch<KdbxBloc>();
    final vm = widget.entry;
    final entry = widget.entry.entry;
    final attached = widget.fields.isAttached;
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: SafeArea(
          top: false,
          left: false,
          child: Column(
            children: <Widget>[
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  const SizedBox(width: 16),
                  EntryIcon(
                    vm: vm,
                    size: 64,
                    fallback: (context) => IconSelectorFormField(
                      initialValue:
                          _pendingIcon ?? SelectedIcon.fromObject(entry),
                      onChanged: (icon) => _pendingIcon = icon,
                      kdbxFile: entry.file,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SizedBox(height: 16),
                        EntryMetaInfo(
                          label: loc.entryInfoGroup,
                          value: attached
                              ? vm.groupNames.join(' » ') // NON-NLS
                              : loc.entryDeletedElsewhere,
                          onTap: attached
                              ? () => moveEntryToGroup(context, vm.entry)
                              : null,
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              ..._fieldKeys!
                  .map((f) {
                    final customKeys = _fieldKeys!
                        .where((e) => _isMovableField(e.item2, commonFields))
                        .map((e) => e.item2)
                        .toList();
                    final position = customKeys.indexOf(f.item2);
                    return EntryField(
                      fieldType: commonFields.isTotp(f.item2)
                          ? FieldType.otp
                          : FieldType.string,
                      key: f.item1,
                      entry: widget.fields,
                      fieldKey: f.item2,
                      commonField: f.item3,
                      pendingEdits: _pendingEdits,
                      hasUnsavedEdit: (field) =>
                          _fieldStateFor(field)?._unsavedEdit != null,
                      onValuesMoved: _rebuildFields,
                      onMove: !_isMovableField(f.item2, commonFields)
                          ? null
                          : (direction) {
                              if (widget.fields.moveKey(
                                f.item2,
                                direction,
                                canMove: (key) =>
                                    _isMovableField(key, commonFields),
                              )) {
                                setState(() => _initFields(commonFields));
                              }
                            },
                      canMoveUp: position > 0,
                      canMoveDown:
                          position >= 0 && position < customKeys.length - 1,
                    );
                  })
                  .expand((el) => [el, const SizedBox(height: 8)]),
              // Its fields are gone from the draft once it was removed here.
              if (vm.passkey case final passkey?
                  when widget.fields.keys.any(KdbxPasskey.isField)) ...[
                EntryPasskeyRow(passkey: passkey, onRemove: _removePasskey),
                const SizedBox(height: 8),
              ],
              AddFieldButton(
                onAddField: (key) async {
                  // The new field would not be listed.
                  if (KdbxPasskey.isField(key)) {
                    context.showSnackBar(loc.entryFieldNameReservedPasskey);
                    return;
                  }
                  final cf = commonFields[key];
                  if (cf == commonFields.otp) {
                    final secret = await _askForTotpSecret(context);
                    if (!mounted || secret == null) {
                      return;
                    }
                    commonFields.setTotp(
                      widget.fields,
                      secret.toUri().toString(),
                    );
                  } else if (commonFields.isTotp(key)) {
                    // These have no editor to enter a value.
                    context.showSnackBar(loc.entryFieldNameReserved);
                    return;
                  } else {
                    if (widget.fields.getString(key) != null ||
                        _pendingEdits.containsKey(key) ||
                        (cf != null &&
                            _fieldStateFor(cf)?._unsavedEdit != null)) {
                      context.showSnackBar(loc.entryFieldNameInUse);
                      return;
                    }
                    widget.fields.setString(
                      key,
                      cf?.protect == true
                          ? ProtectedValue.fromString(CharConstants.empty)
                          : PlainValue(CharConstants.empty),
                    );
                  }
                  _rebuildFields({key});
                },
              ),
              const Divider(),
              ...entry.binaryEntries.map((e) {
                final info = kdbxBloc.attachmentInfo(e.value);
                return InkWell(
                  onTap: () async {
                    await showModalBottomSheet<void>(
                      context: context,
                      builder: (context) => AttachmentBottomSheet(
                        entry: entry,
                        attachment: e,
                      ),
                    );
                  },
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 500),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 8,
                    ),
                    child: Row(
                      children: <Widget>[
                        info == null
                            ? const Icon(AppIcons.attachment)
                            : const Icon(AppIcons.cloud),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                e.key.key,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              info == null
                                  ? Text(
                                      loc.sizeBytes(e.value.value.length),
                                      style: theme.textTheme.bodySmall,
                                    )
                                  : Text(
                                      loc.sizeBytesStoredAuthPassCloud(
                                        info.size,
                                      ),
                                      style: theme.textTheme.bodySmall,
                                    ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
              LinkButton(
                icon: const Icon(AppIcons.attachment),
                onPressed: attached ? _attachFile : null,
                child: Text(loc.entryAddAttachment),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _attachFile() async {
    final entry = widget.entry.entry;
    final picker = MobileFilePicker(context);
    bool current() =>
        mounted && picker.isCurrent && identical(widget.entry.entry, entry);
    final String fileName;
    final Uint8List bytes;
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      final selected = await picker.pick(context);
      if (selected == null) {
        return;
      }
      fileName = selected.info.fileName ?? selected.path;
      bytes = selected.bytes;
    } else {
      final file = await openFile(acceptedTypeGroups: []);
      if (file == null) {
        return;
      }
      fileName = path.basename(file.path);
      bytes = await file.readAsBytes();
    }
    if (!current()) {
      return;
    }
    final analytics = Provider.of<Analytics>(context, listen: false);
    final loc = AppLocalizations.of(context);
    final kdbxBloc = widget.entry.kdbxBloc;

    final attachmentProvider = await kdbxBloc.attachmentProviderForFileSource(
      entry.file,
    );
    if (!current()) {
      return;
    }

    if (attachmentProvider is! AttachmentProviderAuthPassCloud &&
        bytes.lengthInBytes > 10 * 1024) {
      if (!await DialogUtils.showConfirmDialog(
        context: context,
        params: ConfirmDialogParams(
          content: loc.entryAttachmentSizeWarning,
        ),
      )) {
        analytics.events.trackAttachmentAdd(
          AttachmentAddType.canceled,
          path.extension(fileName),
          bytes.lengthInBytes,
        );
        return;
      }
    }
    if (!current()) {
      return;
    }
    analytics.events.trackAttachmentAdd(
      AttachmentAddType.success,
      path.extension(fileName),
      bytes.lengthInBytes,
    );
    await attachmentProvider.attachFile(
      entry: entry,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<OtpAuth?> _askForTotpSecret(BuildContext context) async {
    Future<OtpAuth?> parseInput(String totpCode) async {
      try {
        const migrationPrefix = '${OtpAuthMigration.uriScheme}:'; // NON-NLS
        if (totpCode.startsWith(migrationPrefix)) {
          final uris = decodeOtpMigration(totpCode);
          if (uris.length != 1) {
            final loc = AppLocalizations.of(context);
            await DialogUtils.showErrorDialog(
              context,
              loc.otpUnsupportedMigrationTitle,
              loc.otpUnsupportedMigrationBody(uris.length),
              routeAppend: 'invalidTotpMigration',
            );
            return null;
          }
          return OtpAuth.parse(uris.first);
        }
        return OtpAuth.fromInput(totpCode);
      } on UnsupportedTokenException {
        // Entering it again would not help.
        final loc = AppLocalizations.of(context);
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.otpUnsupportedTokenTitle,
          loc.otpUnsupportedTokenBody,
          routeAppend: 'totpUnsupportedToken',
        );
        return null;
      } catch (_) {
        final loc = AppLocalizations.of(context);
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.otpInvalidKeyTitle,
          loc.otpInvalidKeyBody,
          routeAppend: 'totpInvalidKey',
        );
        return await _askForTotpSecret(context);
      }
    }

    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      try {
        _logger.finer('Opening barcode scanner.');
        final loc = AppLocalizations.of(context);
        final barcodeResult = await BarcodeScanHelper.scanBarcode(
          context,
          titleText: loc.scanQrCodeTitle,
          formats: [
            BarcodeFormat.qrCode,
            BarcodeFormat.microQRCode,
          ],
        );

        if (barcodeResult case ScanResultValid(barcode: final barcode)) {
          // awaited, so that a failure parsing the scanned code reaches the
          // catch below instead of escaping it.
          return await parseInput(barcode.text);
        }
      } catch (_) {
        _logger.warning('Error during barcode scanning.');
      }
    }
    final loc = AppLocalizations.of(context);
    final totpCode = await SimplePromptDialog(
      title: loc.otpPromptTitle,
      helperText: loc.otpPromptHelperText,
      isSecret: true,
    ).show(context);
    if (totpCode == null) {
      return null;
    }
    return parseInput(totpCode);
  }
}

class AttachmentBottomSheet extends StatelessWidget {
  const AttachmentBottomSheet({
    super.key,
    required this.entry,
    required this.attachment,
  });

  final KdbxEntry entry;
  final MapEntry<KdbxKey, KdbxBinary> attachment;

  @override
  Widget build(BuildContext context) {
    final analytics = Provider.of<Analytics>(context);
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ListTile(
          leading: const Icon(AppIcons.open),
          title: Text(loc.entryAttachmentOpenActionLabel),
          onTap: () async {
            analytics.events.trackAttachmentAction('open');
            Navigator.of(context).pop();
            final kdbxBloc = context.read<KdbxBloc>();
            final provider = await kdbxBloc.attachmentProviderForFileSource(
              entry.file,
            );
            final bytes = await provider.readAttachmentBytes(
              entry.file,
              attachment.value,
            );
            final f = await PathUtils().saveToTempDirectory(
              bytes,
              dirPrefix: 'openbinary',
              fileName: attachment.key.key,
            );
            _logger.fine('Opening ${f.path}');
            final result = await OpenFile.open(f.path);
            _logger.fine('finished opening ${result.type}: ${result.message}');
          },
        ),
        ListTile(
          leading: const Icon(AppIcons.share),
          title: Text(loc.entryAttachmentShareActionLabel),
          onTap: () async {
            analytics.events.trackAttachmentAction('share');
            final kdbxBloc = context.read<KdbxBloc>();
            final provider = await kdbxBloc.attachmentProviderForFileSource(
              entry.file,
            );
            final bytes = await provider.readAttachmentBytes(
              entry.file,
              attachment.value,
            );
            final mimeType = lookupMimeType(
              attachment.key.key,
              headerBytes: bytes.length > defaultMagicNumbersMaxLength
                  ? Uint8List.sublistView(
                      bytes,
                      0,
                      defaultMagicNumbersMaxLength,
                    )
                  : null,
            )!;
            _logger.fine('Opening attachment with mimeType $mimeType');

            final tempDir = await PathUtils().getTemporaryDirectory();
            final f = await tempDir.childFile(attachment.key.key).create();
            await f.writeAsBytes(bytes);

            try {
              await SharePlus.instance.share(
                ShareParams(
                  files: [
                    XFile(f.path, mimeType: mimeType),
                  ],
                  subject: loc.entryAttachmentShareSubject,
                ),
              );
            } finally {
              unawaited(f.delete());
            }

            // Share.file('Attachment', attachment.key.key,
            //     attachment.value.value, mimeType);
            Navigator.of(context).pop();
          },
        ),
        if (!AuthPassPlatform.isWeb)
          ListTile(
            leading: const Icon(AppIcons.save),
            title: Text(loc.entryAttachmentSaveActionLabel),
            onTap: () async {
              analytics.events.trackAttachmentAction('saveToDevice');
              Navigator.of(context).pop();
              final kdbxBloc = context.read<KdbxBloc>();
              final provider = await kdbxBloc.attachmentProviderForFileSource(
                entry.file,
              );
              final bytes = await provider.readAttachmentBytes(
                entry.file,
                attachment.value,
              );
              if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
                await FilePickerWritable().openFileForCreate(
                  fileName: attachment.key.key,
                  writer: (file) async {
                    _logger.fine('Opening ${file.path}');
                    await file.writeAsBytes(bytes);
                  },
                );
              } else {
                final saveLocation = await getSaveLocation(
                  suggestedName: attachment.key.key,
                  confirmButtonText: loc.saveButtonLabel,
                );
                if (saveLocation != null) {
                  final outputFile = io.File(saveLocation.path);
                  await outputFile.writeAsBytes(bytes);
                }
              }
            },
          ),
        ListTile(
          leading: const Icon(AppIcons.delete),
          title: Text(loc.entryAttachmentRemoveActionLabel),
          onTap: () async {
            analytics.events.trackAttachmentAction('remove');
            Navigator.of(context).pop();
            final confirm = await DialogUtils.showConfirmDialog(
              context: context,
              params: ConfirmDialogParams(
                content: loc.entryAttachmentRemoveConfirm(attachment.key.key),
              ),
            );
            if (confirm) {
              entry.removeBinary(attachment.key);
            }
          },
        ),
      ],
    );
  }
}

class EntryMetaInfo extends StatelessWidget {
  const EntryMetaInfo({
    super.key,
    this.label,
    this.value,
    this.onTap,
  });

  final String? label;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4.0),
        child: Row(
          //          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.max,
          children: <Widget>[
            ...?onTap == null
                ? null
                : [
                    Icon(
                      AppIcons.edit,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                  ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label!, style: theme.textTheme.bodySmall),
                  Text(
                    value!,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      color: theme.textTheme.bodySmall!.color,
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddFieldButton extends StatefulWidget {
  const AddFieldButton({super.key, required this.onAddField});

  final void Function(KdbxKey key) onAddField;

  @override
  _AddFieldButtonState createState() => _AddFieldButtonState();
}

class _AddFieldButtonState extends State<AddFieldButton> {
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return LinkButton(
      icon: const Icon(AppIcons.addField),
      onPressed: () async {
        final rb = context.findRenderObject() as RenderBox;
        final overlay =
            Overlay.of(context).context.findRenderObject() as RenderBox;
        final position = RelativeRect.fromRect(
          Rect.fromPoints(
            rb.localToGlobal(Offset.zero, ancestor: overlay),
            rb.localToGlobal(
              rb.size.bottomRight(Offset.zero),
              ancestor: overlay,
            ),
          ),
          Offset.zero & overlay.size,
        );
        final commonFields = Provider.of<CommonFields>(context, listen: false);
        final custom = CommonField(
          displayName: loc.entryCustomField,
          key: KdbxKey('__custom'), // NON-NLS
        );
        final fields = commonFields.fields
            .where((f) => !f.legacy)
            .followedBy([custom])
            .map(
              (f) => PopupMenuItem(
                value: f.key,
                child: ListTile(
                  leading: Icon(f.icon),
                  title: Text(f.displayName),
                ),
              ),
            );
        final key = await showMenu<KdbxKey>(
          context: context,
          position: position,
          items: [
            ...fields,
          ],
          initialValue: custom.key,
        );
        if (key != null) {
          if (key == custom.key) {
            await _selectCustomKey();
          } else {
            widget.onAddField(key);
          }
        }
      },
      child: Text(loc.entryAddField),
    );
  }

  Future<void> _selectCustomKey() async {
    final loc = AppLocalizations.of(context);
    final key = await SimplePromptDialog(
      title: loc.entryCustomFieldTitle,
      labelText: loc.entryCustomFieldInputLabel,
    ).show(context);
    if (key != null && key.isNotEmpty) {
      widget.onAddField(KdbxKey(key));
    }
  }
}

class EntryField extends StatefulWidget {
  const EntryField({
    super.key,
    required this.fieldType,
    required this.entry,
    required this.fieldKey,
    this.commonField,
    required this.onValuesMoved,
    this.hasUnsavedEdit,
    this.pendingEdits,
    this.onMove,
    this.canMoveUp = false,
    this.canMoveDown = false,
  });

  final FieldType fieldType;
  final EntryFieldDraft entry;
  final KdbxKey fieldKey;
  final CommonField? commonField;

  /// Called after the field was renamed or deleted, with the keys whose value
  /// is no longer the one their field was showing: the field's own key, and
  /// the key a rename moved the value to. Those fields need a new state.
  final ValueChanged<Set<KdbxKey>> onValuesMoved;

  /// An empty default field can already have text in its editor, before
  /// anything has reached the entry or [pendingEdits].
  final bool Function(CommonField)? hasUnsavedEdit;

  /// Edits which are not saved yet and not in a text field, by field key:
  /// those of hidden protected fields, and the edit a rename carries to the
  /// new key until the field there takes it over. Owned by the parent, so
  /// that they survive the field state being replaced (renaming a field gives
  /// it a new state).
  final Map<KdbxKey, String>? pendingEdits;

  /// Move this field one step in the given direction (-1 or 1) among the
  /// custom fields. Null for common fields, which keep their fixed places.
  final ValueChanged<int>? onMove;

  final bool canMoveUp;
  final bool canMoveDown;

  @override
  _EntryFieldState createState() =>
      // ignore: no_logic_in_create_state
      fieldType == FieldType.otp ? _OtpEntryFieldState() : _EntryFieldState();
}

enum EntryAction {
  copy,
  copyRawData,
  rename,
  protect,
  delete,
  show,
  passwordGenerator,
  generateEmail,
  moveUp,
  moveDown,
}

abstract class FieldDelegate {
  Future<void> generatePassword();

  Future<void> openUrl();
}

class _EntryFieldState extends State<EntryField>
    with StreamSubscriberMixin, TaskStateMixin
    implements FieldDelegate {
  final GlobalKey _formFieldKey = GlobalKey();
  late TextEditingController _controller;
  bool _isValueObscured = false;
  final FocusNode _focusNode = FocusNode();
  late CommonFields _commonFields;

  IntentActionRegistration? _keyboardRegistration;

  // Compare the controller with what it was given. A change to the live
  // entry while this screen is open is not an edit made by this form.
  StringValue? _textSource;

  StringValue? get _fieldValue => widget.entry.getString(widget.fieldKey);

  set _fieldValue(StringValue? value) {
    _textSource = value;
    widget.entry.setString(widget.fieldKey, value);
  }

  /// The value after the user turned off its protection.
  StringValue? _unprotected;

  /// Older versions stored an empty password without protection, so an empty
  /// value does not tell whether a new one needs it.
  bool get _isProtected {
    final value = _fieldValue;
    if (value == null || value.isNullOrEmpty() && value != _unprotected) {
      return value is ProtectedValue || widget.commonField?.protect == true;
    }
    return value is ProtectedValue;
  }

  /// Whether the value must not show up in a preview of what was copied.
  bool get _isSecret =>
      _isProtected || _commonFields.isSecret(widget.fieldKey, _fieldValue);

  final Map<KdbxKey, String> _ownPendingEdits = {};

  Map<KdbxKey, String> get _pendingEdits =>
      widget.pendingEdits ?? _ownPendingEdits;

  /// Edited value of a protected field which was hidden again after it lost
  /// focus, but was not saved yet. It is only written to the entry when the
  /// form is saved, so that discarding the changes restores the old value.
  String? get _pendingText => _pendingEdits[widget.fieldKey];

  set _pendingText(String? value) {
    if (value == null) {
      _pendingEdits.remove(widget.fieldKey);
    } else {
      _pendingEdits[widget.fieldKey] = value;
    }
  }

  String? get _valueCurrent =>
      (_isValueObscured
          ? _pendingText ?? widget.entry.getString(widget.fieldKey)?.getText()
          : _controller.text) ??
      _fieldValue?.getText();

  // An unreadable protected field has no text editor. Its empty controller
  // must not count as a pending edit that would block a reload.
  bool get _unreadableSettings {
    if (widget.fieldKey != KdbxTotp.settings) {
      return false;
    }
    try {
      _fieldValue?.getText();
      return false;
    } on FormatException {
      return true;
    }
  }

  /// The edit which is not written to the entry yet, or null without one.
  /// It is the pending edit while the obscured editor shows, and otherwise
  /// the text field's text - also for an empty protected field, which shows
  /// its text field although it counts as obscured.
  String? get _unsavedEdit {
    if (_unreadableSettings) {
      return null;
    }
    if (_showsObscuredEditor) {
      return _pendingText;
    }
    final stored = _textSource?.getText() ?? CharConstants.empty;
    return _controller.text == stored ? null : _controller.text;
  }

  bool get _showsObscuredEditor =>
      _isValueObscured && _valueCurrent?.isEmpty == false;

  final GlobalKey<HighlightWidgetState> _highlightWidgetKey =
      GlobalKey<HighlightWidgetState>();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_focusNodeChanged);
    _initController();
  }

  /// Sets up the text field and the obscured state from the stored value.
  /// A pending edit is kept while the field is obscured, otherwise it moves
  /// into the text field, which is then the source of the edit.
  void _initController() {
    _textSource = _fieldValue;
    if (_fieldValue is ProtectedValue || widget.commonField?.protect == true) {
      _isValueObscured = true;
      _controller = TextEditingController();
    } else {
      _isValueObscured = false;
      _controller = TextEditingController(
        text: _pendingText ?? _fieldValue?.getText() ?? CharConstants.empty,
      );
      _pendingText = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _commonFields = Provider.of<CommonFields>(context);
    if (widget.fieldKey == _commonFields.password.key) {
      _keyboardRegistration?.dispose();
      final keyboardShortcutEvents = context.watch<KeyboardShortcutEvents>();
      _keyboardRegistration = keyboardShortcutEvents.registerActions({
        GeneratePasswordIntent: CallbackAction(
          onInvoke: (_) => _onGenerateShortcut(),
        ),
      });
    }
  }

  void _focusNodeChanged() {
    if (!_isProtected) {
      return;
    }
    _logger.info(
      'Focus changed to ${_focusNode.hasFocus} (primary: ${_focusNode.hasPrimaryFocus})',
    );
    if (!_focusNode.hasFocus) {
      setState(() {
        final stored = _textSource?.getText() ?? CharConstants.empty;
        _pendingText = _controller.text == stored ? null : _controller.text;
        _isValueObscured = true;
        _logger.finer('${widget.fieldKey} _isProtected= $_isValueObscured');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _logger.finer('building ${widget.fieldKey} ($_isValueObscured)');
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (_unreadableSettings) {
      // Protected Tray settings can contain invalid UTF-8. Keep the bytes
      // out of Flutter diagnostics and leave the field untouched on Save.
      return ListTile(
        leading: const Icon(AppIcons.error),
        title: Text(widget.fieldKey.key),
        subtitle: Text(loc.otpInvalidKeyTitle),
      );
    }
    return Dismissible(
      key: ValueKey(widget.fieldKey),
      background: Container(
        alignment: Alignment.centerLeft,
        color: theme.colorScheme.primaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(AppIcons.copy),
            const SizedBox(height: 4),
            Text(loc.swipeCopyField),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        //        await ClipboardManager.copyToClipBoard(_value.getText());
        await copyValue();
        return false;
      },
      child: HighlightWidget(
        key: _highlightWidgetKey,
        childOnHighlight: Text(
          loc.doneCopiedField,
          style: theme.textTheme.bodyMedium!
              .copyWith(
                color: theme.colorScheme.onSuccess,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              )
              .apply(fontSizeFactor: 1.2),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _buildEntryFieldEditor(),
              ),
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                child: AnimatedCrossFade(
                  duration: const Duration(milliseconds: 300),
                  firstChild: PopupMenuButton<EntryAction>(
                    icon: const Icon(AppIcons.more),
                    offset: const Offset(0, 32),
                    onSelected: _handleMenuEntrySelected,
                    itemBuilder: _buildMenuEntries,
                  ),
                  secondChild: const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: CircularProgressIndicator(),
                  ),
                  crossFadeState: task == null
                      ? CrossFadeState.showFirst
                      : CrossFadeState.showSecond,
                ),
              ),
              //            IconButton(
              //              icon: Icon(Icons.content_copy),
              //              tooltip: 'Copy to clipboard',
              //              onPressed: () {
              //                ClipboardManager.copyToClipBoard(_value.getText());
              //              },
              //            ),
            ],
          ),
        ),
      ),
    );
  }

  bool _nameInUse(KdbxKey key) {
    if (_pendingEdits.containsKey(key)) {
      return true;
    }
    final field = _commonFields[key];
    if (field == null || !field.showByDefault) {
      return widget.entry.getString(key) != null;
    }
    // A default field is reusable only when both the stored value and
    // its editor are empty. Clearing the editor is still an unsaved edit.
    return widget.entry.getString(key)?.getText()?.isNotEmpty == true ||
        widget.hasUnsavedEdit?.call(field) == true;
  }

  void _renameField(String name) {
    final oldKey = widget.fieldKey;
    if (name == oldKey.key || name.trim().isEmpty) {
      return;
    }
    final newKey = KdbxKey(name);
    final loc = AppLocalizations.of(context);
    if (_commonFields.isTotp(newKey) ||
        newKey == _commonFields.otpAuthCompat1Settings.key) {
      context.showSnackBar(loc.entryFieldNameReserved);
      return;
    }
    if (KdbxPasskey.isField(newKey)) {
      context.showSnackBar(loc.entryFieldNameReservedPasskey);
      return;
    }
    // Key equality ignores case. A spelling change still needs a rename.
    if (newKey != oldKey && _nameInUse(newKey)) {
      context.showSnackBar(loc.entryFieldNameInUse);
      return;
    }

    final edit = _unsavedEdit;
    final stored = _fieldValue;
    final protect = _isProtected || _commonFields[newKey]?.protect == true;
    _pendingText = null;
    widget.entry.renameKey(oldKey, newKey);
    // A first password has no stored value yet. Carry its protection to
    // the new editor without writing the user's pending text before Save.
    if (protect && stored is! ProtectedValue) {
      widget.entry.setString(
        newKey,
        ProtectedValue.fromString(stored?.getText() ?? CharConstants.empty),
      );
    }
    if (edit != null) {
      _pendingEdits[newKey] = edit;
    }
    widget.onValuesMoved({oldKey, newKey});
  }

  Future<void> _handleMenuEntrySelected(EntryAction entryAction) async {
    switch (entryAction) {
      case EntryAction.copy:
        await copyValue();
        break;
      case EntryAction.copyRawData:
        // only used by [_OtpEntryFieldState]
        throw UnsupportedError('Field does not support this action.');
      case EntryAction.rename:
        final loc = AppLocalizations.of(context);
        final key = await SimplePromptDialog(
          title: loc.entryRenameFieldPromptTitle,
          labelText: loc.entryRenameFieldPromptLabel,
          initialValue: widget.fieldKey.key,
        ).show(context);
        if (mounted && key != null) {
          _renameField(key);
        }
        break;
      case EntryAction.passwordGenerator:
        await _launchPasswordGenerator();
        break;
      case EntryAction.protect:
        // Only the stored value is converted. An edit which is not saved
        // yet (pending, or in the text field) is carried over and written
        // with the form.
        final storedText =
            widget.entry.getString(widget.fieldKey)?.getText() ??
            CharConstants.empty;
        final pending = _unsavedEdit;
        setState(() {
          _unprotected = _isProtected ? PlainValue(storedText) : null;
          _fieldValue = _unprotected ?? ProtectedValue.fromString(storedText);
          _pendingText = pending;
          _initController();
        });
        if (pending != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) {
              return;
            }
            final state = _formFieldKey.currentState;
            if (state is FormFieldState<String>) {
              state.didChange(pending);
            }
          });
        }
        break;
      case EntryAction.moveUp:
        widget.onMove?.call(-1);
        break;
      case EntryAction.moveDown:
        widget.onMove?.call(1);
        break;
      case EntryAction.delete:
        _pendingText = null;
        widget.entry.removeString(widget.fieldKey);
        widget.onValuesMoved({widget.fieldKey});
        break;
      case EntryAction.show:
        FullScreenHud.show(context, (context) {
          return FullScreenHud(
            value: _valueCurrent ?? CharConstants.empty,
          );
        });
        break;
      case EntryAction.generateEmail:
        context.events.trackEntryAction(EntryActionType.generateEmail);
        final bloc = context.read<AuthPassCloudBloc>();
        if (bloc.tokenStatus != TokenStatus.confirmed) {
          await Navigator.of(context).push(AuthPassCloudAuthScreen.route());
        } else {
          await asyncRunTask(() async {
            final address = await bloc.createMailbox(
              entryUuid: widget.entry.entryUuid,
            );
            setState(() {
              _pendingText = null;
              _isValueObscured = false;
              _controller.text = address!;
              _fieldValue = PlainValue(_controller.text);
              copyValue();
            });
          });
        }
        break;
    }
  }

  List<PopupMenuEntry<EntryAction>> _buildMenuEntries(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return <PopupMenuEntry<EntryAction>>[
      PopupMenuItem(
        value: EntryAction.copy,
        child: ListTile(
          leading: const Icon(AppIcons.copy),
          title: Text(loc.swipeCopyField),
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: EntryAction.rename,
        child: ListTile(
          leading: const Icon(AppIcons.edit),
          title: Text(loc.fieldRename),
        ),
      ),
      if (widget.onMove != null) ...[
        PopupMenuItem(
          value: EntryAction.moveUp,
          enabled: widget.canMoveUp,
          child: ListTile(
            leading: const Icon(AppIcons.moveUp),
            title: Text(loc.fieldMoveUp),
          ),
        ),
        PopupMenuItem(
          value: EntryAction.moveDown,
          enabled: widget.canMoveDown,
          child: ListTile(
            leading: const Icon(AppIcons.moveDown),
            title: Text(loc.fieldMoveDown),
          ),
        ),
      ],
      PopupMenuItem(
        value: EntryAction.passwordGenerator,
        child: ListTile(
          leading: const Icon(AppIcons.generate),
          title: Text(loc.generatePassword),
          //            subtitle: null,
        ),
      ),
      ...?_buildMenuEntriesAuthPassCloud(context),
      PopupMenuItem(
        value: EntryAction.protect,
        child: ListTile(
          leading: Icon(
            _isProtected ? AppIcons.unprotect : AppIcons.protect,
          ),
          title: Text(_isProtected ? loc.fieldUnprotect : loc.fieldProtect),
        ),
      ),
      PopupMenuItem(
        value: EntryAction.delete,
        child: ListTile(
          leading: const Icon(AppIcons.delete),
          title: Text(loc.deleteAction),
        ),
      ),
      PopupMenuItem(
        value: EntryAction.show,
        child: ListTile(
          //                    leading: Icon(Icons.present_to_all),
          leading: const Icon(AppIcons.qrCode),
          title: Text(loc.fieldPresent),
        ),
      ),
    ];
  }

  @override
  Future<void> openUrl() => openEntryUrl(context, _valueCurrent!);

  @override
  Future<void> generatePassword() => _generatePassword();

  Future<void> _generatePassword() async {
    context.events.trackEntryAction(EntryActionType.generatePassword);
    final appData = await Provider.of<AppDataBloc>(
      context,
      listen: false,
    ).load();
    if (!mounted) {
      return;
    }
    final length = appData.passwordGeneratorLength ?? 16;
    await _generatedPassword(
      PasswordGenerator.singleton().generatePassword(
        CharacterSet.forQuickGeneration(appData.passwordGeneratorCharacterSets),
        length,
      ),
    );
  }

  /// Never replaces a password without asking.
  Future<void> _onGenerateShortcut() async {
    if (ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (_valueCurrent?.isNotEmpty == true) {
      await _launchPasswordGenerator();
    } else {
      await _generatePassword();
    }
  }

  Future<void> _launchPasswordGenerator() async {
    final password = await Navigator.of(
      context,
    ).push(PasswordGeneratorScreen.route(finishButton: FinishButtonStyle.done));
    if (password != null && mounted) {
      await _generatedPassword(password);
    }
  }

  Future<void> _generatedPassword(String password) async {
    setState(() {
      _pendingText = null;
      _isValueObscured = false;
      _controller.text = password;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
      _focusNode.requestFocus();
    });
    // The text field may only be built with the next frame, in which case it
    // does not notice the new text, so tell the form about the change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final state = _formFieldKey.currentState;
      if (state is FormFieldState<String>) {
        state.didChange(password);
      }
    });
    // Also a secret in a field without protection.
    await copySecret(password);
    _showCopied();
  }

  void _showCopied() => _highlightWidgetKey.currentState?.triggerHighlight();

  Future<bool> copyValue() async {
    await copyText(_valueCurrent ?? CharConstants.empty, isSecret: _isSecret);
    _showCopied();
    return true;
  }

  Widget _buildEntryFieldEditor() => _showsObscuredEditor
      ? _buildObscuredEntryFieldEditor()
      : _buildStringEntryFieldEditor();

  Widget _buildObscuredEntryFieldEditor() {
    return FormField<String>(
      onSaved: (_) => _saveEdit(),
      builder: (_) => _buildObscuredEntryFieldEditorContent(),
    );
  }

  void _saveEdit() {
    final pending = _unsavedEdit;
    if (pending != null) {
      _fieldValue = _isProtected
          ? ProtectedValue.fromString(pending)
          : PlainValue(pending);
      _pendingText = null;
    }
  }

  Widget _buildObscuredEntryFieldEditorContent() {
    return ObscuredEntryFieldEditor(
      onPressed: () {
        setState(() {
          _controller.text = _valueCurrent ?? CharConstants.empty;
          // the text field is the source of the edit from now on.
          _pendingText = null;
          _controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _controller.text.length,
          );
          _isValueObscured = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _focusNode.requestFocus();
            _logger.finer('requesting focus.');
          });
        });
      },
      onShowPressed: () {
        _handleMenuEntrySelected(EntryAction.show);
      },
      fieldKey: widget.fieldKey,
      commonField: widget.commonField,
    );
  }

  Widget _buildStringEntryFieldEditor() {
    return SecretTextField(
      isSecret: _isSecret,
      child: StringEntryFieldEditor(
        onSaved: (_) => _saveEdit(),
        isProtected: _isProtected,
        fieldKey: widget.fieldKey,
        commonField: widget.commonField,
        controller: _controller,
        formFieldKey: _formFieldKey,
        focusNode: _focusNode,
        delegate: this,
      ),
    );
  }

  @override
  void dispose() {
    _logger.fine(
      'EntryFieldState.dispose() - ${widget.key} (${widget.fieldKey})',
    );
    _keyboardRegistration?.dispose();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<PopupMenuEntry<EntryAction>>? _buildMenuEntriesAuthPassCloud(
    BuildContext context,
  ) {
    final authPassCloud = context.read<AuthPassCloudBloc>();
    if (authPassCloud.featureFlags.authpassCloud != true) {
      return null;
    }
    if (authPassCloud.tokenStatus != TokenStatus.confirmed) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    return [
      PopupMenuItem(
        value: EntryAction.generateEmail,
        child: ListTile(
          leading: const Icon(AppIcons.cloud),
          title: Text(loc.fieldGenerateEmail),
          subtitle: const Text(Env.AuthPassCloud),
        ),
      ),
    ];
  }
}

class _OtpEntryFieldState extends _EntryFieldState {
  Timer? _timer;

  late EntryCode _code;

  // Token changes are staged on the draft. There is no text editor.
  @override
  String? get _unsavedEdit => null;

  @override
  String get _valueCurrent =>
      widget.entry.getString(widget.fieldKey)?.getText() ?? CharConstants.empty;

  Totp? _updateOtp() {
    final code = EntryCode.read(widget.entry.getString, widget.fieldKey);
    setState(() => _code = code);
    return code.totp;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer == null) {
      _updateOtp();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        _updateOtp();
      });
    }
  }

  @override
  void dispose() {
    super.dispose();
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<bool> copyValue() async {
    // Both the stored token and the time step can change between ticks.
    final otp = _updateOtp();
    if (otp == null) {
      return false;
    }
    await copySecret(otp.code);
    _showCopied();
    return true;
  }

  @override
  Widget _buildEntryFieldEditor() {
    final otp = _code.totp;
    if (otp == null) {
      return Text(_code.errorText(AppLocalizations.of(context)));
    }
    return OtpFieldEntryEditor(
      period: otp.period,
      elapsed: otp.elapsed,
      otpCode: otp.code,
    );
  }

  @override
  Future<void> _handleMenuEntrySelected(EntryAction entryAction) async {
    if (entryAction == EntryAction.copyRawData) {
      try {
        await copySecret(_valueCurrent);
      } on FormatException {
        if (mounted) {
          context.showSnackBar(AppLocalizations.of(context).otpInvalidKeyBody);
        }
      }
      return;
    }
    return super._handleMenuEntrySelected(entryAction);
  }

  @override
  List<PopupMenuEntry<EntryAction>> _buildMenuEntries(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return super
        ._buildMenuEntries(context)
        .where(
          (item) =>
              item is PopupMenuItem &&
              const [
                EntryAction.delete,
                EntryAction.copy,
              ].contains((item as PopupMenuItem).value),
        )
        .followedBy([
          PopupMenuItem(
            value: EntryAction.copyRawData,
            child: ListTile(
              leading: const Icon(AppIcons.code),
              title: Text(loc.otpCopySecretActionLabel),
            ),
          ),
        ])
        .toList();
  }
}

class ObscuredEntryFieldEditor extends StatelessWidget {
  const ObscuredEntryFieldEditor({
    super.key,
    required this.onPressed,
    required this.onShowPressed,
    required this.commonField,
    required this.fieldKey,
  });

  final CommonField? commonField;
  final KdbxKey fieldKey;
  final VoidCallback onPressed;
  final VoidCallback onShowPressed;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final icon = commonField?.icon;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        Semantics(
          button: true,
          hint: loc.entryFieldProtected,
          child: InkWell(
            onTap: onPressed,
            child: InputDecorator(
              decoration: InputDecoration(
                prefixIcon: icon == null ? null : Icon(icon),
                labelText: commonField?.displayName ?? fieldKey.key,
                filled: true,
              ),
              child: ExcludeSemantics(
                child: Text(
                  nonNls('\u2022') * 12,
                  maxLines: 1,
                  style: AuthPassTheme.monoStyle,
                ),
              ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(AppIcons.visible),
          tooltip: loc.entryFieldActionRevealField,
          onPressed: onShowPressed,
        ),
      ],
    );
  }
}

class StringEntryFieldEditor extends StatelessWidget {
  const StringEntryFieldEditor({
    super.key,
    required this.isProtected,
    required this.onSaved,
    required this.controller,
    required this.formFieldKey,
    required this.focusNode,
    required this.commonField,
    required this.fieldKey,
    required this.delegate,
  });

  final Key formFieldKey;
  final FocusNode focusNode;
  final CommonField? commonField;
  final KdbxKey fieldKey;
  final bool isProtected;
  final TextEditingController? controller;
  final FormFieldSetter<String> onSaved;
  final FieldDelegate delegate;

  @override
  Widget build(BuildContext context) {
    final commonFields = Provider.of<CommonFields>(context);
    final loc = AppLocalizations.of(context);
    final color = ThemeUtil.iconColor(Theme.of(context), null);
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        TextFormField(
          key: formFieldKey,
          maxLines: null,
          focusNode: focusNode,
          style: isProtected
              ? AuthPassTheme.monoStyle
              : const TextStyle(fontFeatures: AuthPassTheme.exactCharacters),
          decoration: InputDecoration(
            filled: true,
            prefixIcon: commonField?.icon == null
                ? null
                : Icon(commonField!.icon),
            labelText: commonField?.displayName ?? fieldKey.key,
          ),
          keyboardType: commonField?.keyboardType,
          autocorrect: commonField?.autocorrect ?? true,
          enableSuggestions: commonField?.enableSuggestions ?? true,
          textCapitalization:
              commonField?.textCapitalization ?? TextCapitalization.sentences,
          controller: controller,
          onChanged: (_) => AndroidPopupSession.userEdit(),
          onSaved: onSaved,
          contextMenuBuilder: SecretTextField.contextMenu,
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller!,
          builder: (context, value, child) {
            if (fieldKey == commonFields.password.key &&
                controller!.text.isEmpty) {
              return IconButton(
                tooltip: '${loc.menuItemGeneratePassword} (cmd+g)', // NON-NLS
                icon: const Icon(AppIcons.generate),
                onPressed: delegate.generatePassword,
                color: color,
              );
            }
            if (fieldKey == commonFields.url.key &&
                controller!.text.isNotEmpty) {
              return IconButton(
                tooltip: '${loc.actionOpenUrl} (shift+cmd+U)', // NON-NLS
                icon: const Icon(AppIcons.open),
                onPressed: delegate.openUrl,
                color: color,
              );
            }
            return const SizedBox();
          },
        ),
      ],
    );
  }
}

class HighlightWidget extends StatefulWidget {
  const HighlightWidget({super.key, this.child, this.childOnHighlight});

  final Widget? child;
  final Widget? childOnHighlight;

  @override
  HighlightWidgetState createState() => HighlightWidgetState();
}

class HighlightWidgetState extends State<HighlightWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  Animation<Decoration>? _decorationAnimation;
  late Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _controller.addStatusListener(_animationStatusChanged);
  }

  void _animationStatusChanged(AnimationStatus status) {
    _logger.finer('Highlight animation status changed: $status');
    if (status == AnimationStatus.completed) {
      setState(() {
        _decorationAnimation = null;
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _decorationAnimation == null
        ? widget.child!
        /* Stack(children: [
            widget.child,
            Positioned.fill(
                child: Opacity(
              opacity: 0.9,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.green.withOpacity(0.5),
                    backgroundBlendMode: BlendMode.color,
                    /*boxShadow: const [BoxShadow(blurRadius: 2)]*/
                  ),
                  child: Center(child: widget.childOnHighlight)),
            ))
          ])*/
        : Stack(
            clipBehavior: Clip.none,
            children: [
              widget.child!,
              Positioned.fill(
                top: -4,
                bottom: -4,
                child: FadeTransition(
                  opacity: _opacity,
                  child: DecoratedBoxTransition(
                    decoration: _decorationAnimation!,
                    child: Center(child: widget.childOnHighlight),
                  ),
                ),
              ),
            ],
          );
  }

  void triggerHighlight() {
    final color = Theme.of(context).colorScheme.success;
    final tween = DecorationTween(
      begin: BoxDecoration(
        color: color.withValues(alpha: 0.8),
        //        backgroundBlendMode: BlendMode.color,
      ),
      end: BoxDecoration(
        color: color,
        //        backgroundBlendMode: BlendMode.color,
      ),
      //      end: const BoxDecoration(color: Color(0xffffffff), backgroundBlendMode: BlendMode.overlay),
    );
    setState(() {
      _decorationAnimation = CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
      ).drive(tween);
      _opacity = CurvedAnimation(
        parent: _controller,
        curve: Curves.easeIn,
      ).drive(Tween(begin: 1, end: 0));
      _controller.forward(from: 0);
    });
  }
}
