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
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/entry_field_draft.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/barcodescan_screen.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/entry_actions.dart';
import 'package:authpass/ui/screens/entry_code.dart';
import 'package:authpass/ui/screens/entry_form.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/entry_totp.dart';
import 'package:authpass/ui/screens/entry_view.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/hud.dart';
import 'package:authpass/ui/screens/mail/first_address_screen.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/icon_selector.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/opened_files.dart';
import 'package:authpass/utils/otp_migration.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/secret_clipboard.dart';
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
  const EntryDetailsScreen({super.key, required this.entry, this.edit = false});

  static Route<void> route({
    required KdbxEntry entry,
    Key? key,
    bool edit = false,
  }) => MaterialPageRoute(
    settings: const RouteSettings(name: '/entry'),
    builder: (context) => EntryDetailsScreen(
      key: key,
      entry: entry,
      edit: edit,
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

  /// Shows the form of the screen with [key].
  static void startEditing(GlobalKey? key) {
    final state = key?.currentState;
    if (state is _EntryDetailsScreenState) {
      state._startEditing();
    }
  }

  final KdbxEntry entry;

  /// Whether it starts with the form.
  final bool edit;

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

  /// The field in which the form starts.
  KdbxKey? _firstField;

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
    _firstField = null;
  }

  void _startEditing({KdbxKey? firstField}) {
    if (!_editing) {
      setState(() {
        _createDraft();
        _firstField = firstField;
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
      _editing = _isNew || widget.edit;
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
    if (!widget.entry.isInTree && !isFormDirty) {
      return removedObjectScreen(
        widget.entry.isRemovedByMerge
            ? AppLocalizations.of(context).entryDeletedElsewhere
            : null,
      );
    }
    final env = Provider.of<Env>(context);
    // final vm = entryViewModel!;
    final vm = EntryViewModel(widget.entry, context.watch<KdbxBloc>());
    final entry = widget.entry;
    final loc = AppLocalizations.of(context);
    if (_editing) {
      return _buildForm(vm);
    }
    // Filling a login must not change anything.
    final isReadOnly =
        View.of(context).platformDispatcher.defaultRouteName ==
        nonNls('/autofill');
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
          if (!isReadOnly) ...[
            if (_fields.isAttached && !entry.isInRecycleBin()) ...[
              _favoriteButton(loc),
            ],
            TextButton.icon(
              icon: const Icon(AppIcons.edit),
              label: Text(loc.editAction),
              onPressed: _startEditing,
            ),
            Builder(
              builder: (context) => IconButton(
                key: const ValueKey('appBarOverflowMenu'),
                icon: const Icon(AppIcons.more),
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onPressed: _fields.isAttached || env.isDebug
                    ? () => _showMenu(context, isDebug: env.isDebug)
                    : null,
              ),
            ),
          ],
        ],
      ),
      body: Form(
        // Saving goes through it, also when only the entry changed.
        key: formKey,
        child: EntryView(
          vm: vm,
          onEdit: isReadOnly ? null : _startEditing,
          onAddWebsite:
              !isReadOnly && _fields.isAttached && !entry.isInRecycleBin()
              ? () => _startEditing(
                  firstField: context.read<CommonFields>().url.key,
                )
              : null,
        ),
      ),
    );
  }

  Future<void> _showMenu(BuildContext button, {required bool isDebug}) {
    final entry = widget.entry;
    return showActionMenu(
      context,
      title:
          entry.label?.takeUnlessBlank() ??
          AppLocalizations.of(context).noTitle,
      position: menuPositionOf(button),
      actions: [
        if (_fields.isAttached) ...[
          ...GroupActions.of(context).actionsForEntry(
            entry,
            // On a phone, this covers the list.
            canSelect: MainLayout.of(context) != MainLayout.phone,
          ),
        ],
        if (isDebug) ...[
          MenuAction(
            icon: AppIcons.bug,
            title: nonNls('Debug: Copy XML'),
            onSelected: () =>
                copySecret(entry.toXml().toXmlString(pretty: true)),
          ),
        ],
      ],
    );
  }

  /// Deletes the entry from within its form, which may have unsaved edits.
  Future<void> _deleteWhileEditing() async {
    await _stopEditing();
    if (mounted &&
        !_editing &&
        _fields.isAttached &&
        !widget.entry.isInRecycleBin()) {
      GroupActions.of(context).trash([widget.entry]);
    }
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
            firstField: _firstField,
            onDelete:
                _isNew || !_fields.isAttached || widget.entry.isInRecycleBin()
                ? null
                : _deleteWhileEditing,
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
  Widget removedObjectScreen(String? message) {
    final route = ModalRoute.of(context);
    if (route != null && !route.isFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route.isActive && !kdbxObject.isInTree) {
          route.navigator?.removeRoute(route);
        }
      });
    }
    return Scaffold(
      appBar: AppBar(),
      body: message == null ? null : Center(child: Text(message)),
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
        final navigator = Navigator.of(context, rootNavigator: true);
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
            if (!mounted &&
                (e is! StorageUnreachableException || !navigator.mounted)) {
              rethrow;
            }
            saveAgain = await DialogUtils.showSaveError(
              mounted ? context : navigator.context,
              e,
              change: kdbxBloc.openedFilesKdbx.contains(file)
                  ? UnsavedChange.kept
                  : UnsavedChange.undone,
            );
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
    this.firstField,
    this.onDelete,
  });

  final EntryViewModel entry;
  final EntryFieldDraft fields;

  /// The field which has the cursor at the start.
  final KdbxKey? firstField;

  /// Null if the entry can't be deleted from here.
  final VoidCallback? onDelete;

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
    _fieldKeys =
        [
              commonFields.title,
              commonFields.userName,
              commonFields.password,
              commonFields.url,
              commonFields.otp,
              commonFields.otpAuthLegacy,
              commonFields.notes,
            ]
            .where(
              (f) =>
                  f.showByDefault || !fields.getString(f.key).isNullOrEmpty(),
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
      if (widget.firstField case final firstField?) {
        _focusField(firstField);
      }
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
    final vm = widget.entry;
    final entry = widget.entry.entry;
    final attached = widget.fields.isAttached;
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);

    final movable = [
      for (final field in _fieldKeys!) ...[
        if (_isMovableField(field.item2, commonFields)) ...[field.item2],
      ],
    ];
    final code = [
      for (final field in _fieldKeys!) ...[
        if (commonFields.isTotp(field.item2)) ...[field],
      ],
    ];
    final own = [
      for (final field in _fieldKeys!) ...[
        if (field.item3 == null && !commonFields.isTotp(field.item2)) ...[
          field,
        ],
      ],
    ];
    final groups = vm.groupNames;
    return SingleChildScrollView(
      child: SafeArea(
        top: false,
        left: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SizedBox.square(
                        dimension: 60,
                        child: EntryIcon(
                          vm: vm,
                          size: 52,
                          fallback: (context) => IconSelectorFormField(
                            initialValue:
                                _pendingIcon ?? SelectedIcon.fromObject(entry),
                            onChanged: (icon) => _pendingIcon = icon,
                            kdbxFile: entry.file,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: _common(commonFields.title)),
                    ],
                  ),
                  _common(commonFields.userName),
                  _common(commonFields.password),
                  _common(commonFields.url),
                  for (final field in code) ...[_field(field)],
                  if (KdbxTotp.preferredField(widget.fields.getString) ==
                      null) ...[
                    EntryFormPart(
                      label: loc.entryCode,
                      child: EntryPickBox(
                        label: loc.entryCode,
                        icon: AppIcons.time,
                        onTap: _setUpCode,
                        child: Text(
                          _canScan
                              ? loc.entryFormScanCode
                              : loc.entryFormTypeCode,
                        ),
                      ),
                    ),
                  ],
                  // Its fields are gone from the draft once it was removed
                  // here.
                  if (vm.passkey case final passkey?
                      when widget.fields.keys.any(KdbxPasskey.isField)) ...[
                    EntryPasskeyRow(passkey: passkey, onRemove: _removePasskey),
                  ],
                  EntryFormPart(
                    label: loc.entryFormGroup,
                    child: EntryPickBox(
                      label: loc.entryFormGroup,
                      icon: AppIcons.folder,
                      onTap: attached
                          ? () => GroupActions.of(context).pickAndMove([entry])
                          : null,
                      child: Text(
                        !attached
                            ? loc.entryDeletedElsewhere
                            // The first one is the vault.
                            : (groups.length > 1 ? groups.skip(1) : groups)
                                  .join(CharConstants.chevronRight),
                      ),
                    ),
                  ),
                  if (own.isNotEmpty) ...[
                    EntryFormHeader(loc.entryFormMoreFields),
                    for (final field in own) ...[
                      _field(field, movable: movable),
                    ],
                  ],
                  const SizedBox(height: 16),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AddFieldButton(onAddField: _addField),
                  ),
                  _common(commonFields.notes),
                  EntryFormHeader(loc.entryAttachments),
                  for (final attachment in entry.binaryEntries) ...[
                    AttachmentTile(
                      entry: entry,
                      attachment: attachment,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      icon: const Icon(AppIcons.attachment),
                      onPressed: attached ? _attachFile : null,
                      label: Text(loc.entryAddAttachment),
                    ),
                  ),
                  if (widget.onDelete case final onDelete?) ...[
                    const Divider(height: 48),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        icon: const Icon(AppIcons.delete),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                          iconColor: theme.colorScheme.error,
                        ),
                        onPressed: onDelete,
                        label: Text(loc.entryFormDelete),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A default field, which always has its place in the form.
  Widget _common(CommonField field) =>
      _field(_fieldKeys!.firstWhere((f) => f.item3 == field));

  Widget _field(
    Tuple3<GlobalKey<_EntryFieldState>, KdbxKey, CommonField?> field, {
    List<KdbxKey> movable = const [],
  }) {
    final commonFields = Provider.of<CommonFields>(context, listen: false);
    bool canMove(KdbxKey key) => _isMovableField(key, commonFields);
    final key = field.item2;
    final position = movable.indexOf(key);
    final isMovable = position >= 0 && movable.length > 1;
    final child = EntryField(
      fieldType: commonFields.isTotp(key) ? FieldType.otp : FieldType.string,
      key: field.item1,
      entry: widget.fields,
      fieldKey: key,
      commonField: field.item3,
      pendingEdits: _pendingEdits,
      hasUnsavedEdit: (field) => _fieldStateFor(field)?._unsavedEdit != null,
      onValuesMoved: _rebuildFields,
      onSetUpCode: _setUpCode,
      onMove: isMovable
          ? (direction) {
              if (widget.fields.moveKey(key, direction, canMove: canMove)) {
                setState(() => _initFields(commonFields));
              }
            }
          : null,
      canMoveUp: position > 0,
      canMoveDown: position < movable.length - 1,
    );
    if (position < 0) {
      return child;
    }
    return EntryFieldDropTarget(
      key: ValueKey(key),
      fieldKey: key,
      order: movable,
      onDrop: (dragged) {
        if (widget.fields.moveTo(dragged, key, canMove: canMove)) {
          setState(() => _initFields(commonFields));
        }
      },
      child: Padding(
        padding: EdgeInsets.only(top: position == 0 ? 0 : 8),
        child: child,
      ),
    );
  }

  static final _canScan = AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid;

  /// Adds a one-time code, or replaces the one of the entry.
  Future<void> _setUpCode() async {
    final commonFields = Provider.of<CommonFields>(context, listen: false);
    final secret = await _askForTotpSecret(context);
    if (!mounted || secret == null) {
      return;
    }
    commonFields.setTotp(widget.fields, secret.toUri().toString());
    _rebuildFields({commonFields.otp.key});
  }

  void _addField(KdbxKey key) {
    final loc = AppLocalizations.of(context);
    final commonFields = Provider.of<CommonFields>(context, listen: false);
    // The new field would not be listed.
    if (KdbxPasskey.isField(key)) {
      context.showSnackBar(loc.entryFieldNameReservedPasskey);
      return;
    }
    if (commonFields.isTotp(key)) {
      // These have no editor to enter a value.
      context.showSnackBar(loc.entryFieldNameReserved);
      return;
    }
    final commonField = commonFields[key];
    if (commonField != null ||
        widget.fields.getString(key) != null ||
        _pendingEdits.containsKey(key)) {
      context.showSnackBar(loc.entryFieldNameInUse);
      return;
    }
    widget.fields.setString(key, PlainValue(CharConstants.empty));
    _rebuildFields({key});
    // The value comes next.
    _focusField(key);
  }

  /// Puts the cursor into a field after the next frame, which also scrolls it
  /// into view.
  void _focusField(KdbxKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _stateForKey(key)?._focusNode.requestFocus();
    });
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
    final navigator = Navigator.of(context);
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
    await _withAttachment(
      navigator,
      () => attachmentProvider.attachFile(
        entry: entry,
        fileName: fileName,
        bytes: bytes,
      ),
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
              error: null,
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

    if (_canScan) {
      try {
        _logger.finer('Opening barcode scanner.');
        final scanned = await BarcodeScanHelper.scanQrCode(context);
        if (scanned != null) {
          // awaited, so that a failure parsing the scanned code reaches the
          // catch below instead of escaping it.
          return await parseInput(scanned);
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

/// Runs [action] with an attachment which can be in AuthPass Cloud. If that is
/// not possible right now, says why and returns null. Asks for a missing
/// sign-in and then tries again.
///
/// Takes the [navigator], as the form or the sheet can be closed by now.
Future<T?> _withAttachment<T>(
  NavigatorState navigator,
  Future<T> Function() action,
) async {
  var signedIn = false;
  while (true) {
    try {
      return await action();
    } on StorageUnreachableException catch (e) {
      if (!navigator.mounted) {
        return null;
      }
      final context = navigator.context;
      await DialogUtils.showNoConnection(
        context,
        AppLocalizations.of(context).noConnectionText(e.nameOnScreen),
      );
      return null;
    } on AttachmentUnavailableException catch (e) {
      if (!navigator.mounted) {
        return null;
      }
      final context = navigator.context;
      final loc = AppLocalizations.of(context);
      await DialogUtils.showSimpleAlertDialog(
        context,
        loc.attachmentUnavailableTitle,
        switch (e.problem) {
          AttachmentProblem.missing => loc.attachmentMissing,
          AttachmentProblem.changed => loc.attachmentChanged,
          AttachmentProblem.unknownFormat => loc.attachmentUnknownFormat,
        },
        routeAppend: 'attachmentUnavailable',
      );
      return null;
    } on CloudSignInRequiredException {
      if (signedIn) {
        rethrow;
      }
      if (!navigator.mounted) {
        return null;
      }
      final context = navigator.context;
      final loc = AppLocalizations.of(context);
      signedIn = await DialogUtils.signInToCloud(
        context,
        title: loc.attachmentSignInTitle,
        content: loc.attachmentSignInBody,
      );
      if (!signedIn) {
        return null;
      }
    }
  }
}

/// Opens an attachment with another program, and says why if it can't be
/// loaded.
Future<void> openAttachment(
  NavigatorState navigator,
  @NonNls String name,
  Future<Uint8List> Function() read,
) async {
  final bytes = await _withAttachment(navigator, read);
  if (bytes == null) {
    return;
  }
  final f = await PathUtils().saveToTempDirectory(
    bytes,
    dirPrefix: 'openbinary',
    fileName: name,
  );
  // Neither the path nor the message, which can have the name.
  final result = await OpenFile.open(f.path);
  _logger.fine('finished opening ${result.type}');
}

/// An attachment in a list. Tapping it shows what can be done with it.
class AttachmentTile extends StatelessWidget {
  const AttachmentTile({
    super.key,
    required this.entry,
    required this.attachment,
    this.contentPadding,
  });

  final KdbxEntry entry;
  final MapEntry<KdbxKey, KdbxBinary> attachment;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final info = context.watch<KdbxBloc>().attachmentInfo(attachment.value);
    return ListTile(
      contentPadding: contentPadding,
      leading: Icon(info == null ? AppIcons.attachment : AppIcons.cloud),
      title: Text(attachment.key.key),
      subtitle: Text(
        info == null
            ? loc.sizeBytes(attachment.value.value.length)
            : loc.sizeBytesStoredAuthPassCloud(info.size),
      ),
      trailing: const Icon(AppIcons.chevronRight),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) =>
            AttachmentBottomSheet(entry: entry, attachment: attachment),
      ),
    );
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

  /// Returns null if it can't be loaded, and says why.
  Future<Uint8List?> _read(BuildContext context) async {
    final kdbxBloc = context.read<KdbxBloc>();
    return await _withAttachment(
      Navigator.of(context),
      () => kdbxBloc.readAttachment(attachment.value),
    );
  }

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
            await openAttachment(
              Navigator.of(context),
              attachment.key.key,
              () => kdbxBloc.readAttachment(attachment.value),
            );
          },
        ),
        // Linux has nothing to share files with.
        if (!AuthPassPlatform.isLinux) ...[
          ListTile(
            leading: const Icon(AppIcons.share),
            title: Text(loc.entryAttachmentShareActionLabel),
            onTap: () async {
              analytics.events.trackAttachmentAction('share');
              final bytes = await _read(context);
              if (bytes == null) {
                return;
              }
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

              final f = await PathUtils().saveToTempDirectory(
                bytes,
                dirPrefix: 'sharebinary',
                fileName: attachment.key.key,
              );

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
                // On a computer, the other program can still have to read it.
                // It is deleted later, like a file which was opened.
                if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
                  unawaited(f.parent.delete(recursive: true));
                }
              }

              // Share.file('Attachment', attachment.key.key,
              //     attachment.value.value, mimeType);
              Navigator.of(context).pop();
            },
          ),
        ],
        if (!AuthPassPlatform.isWeb)
          ListTile(
            leading: const Icon(AppIcons.save),
            title: Text(loc.entryAttachmentSaveActionLabel),
            onTap: () async {
              analytics.events.trackAttachmentAction('saveToDevice');
              Navigator.of(context).pop();
              final bytes = await _read(context);
              if (bytes == null) {
                return;
              }
              if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
                await FilePickerWritable().openFileForCreate(
                  fileName: safeFileName(attachment.key.key),
                  writer: (file) async {
                    await file.writeAsBytes(bytes);
                  },
                );
              } else {
                final saveLocation = await getSaveLocation(
                  suggestedName: safeFileName(attachment.key.key),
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

/// Asks for the name of another field.
class AddFieldButton extends StatelessWidget {
  const AddFieldButton({super.key, required this.onAddField});

  final ValueChanged<KdbxKey> onAddField;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FilledButton.tonalIcon(
      icon: const Icon(AppIcons.addField),
      label: Text(loc.entryAddField),
      onPressed: () async {
        final key = await SimplePromptDialog(
          title: loc.entryCustomFieldTitle,
          labelText: loc.entryCustomFieldInputLabel,
        ).show(context);
        if (key != null && key.trim().isNotEmpty) {
          onAddField(KdbxKey(key));
        }
      },
    );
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
    this.onSetUpCode,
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

  /// Replaces the token of a one-time code.
  final VoidCallback? onSetUpCode;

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
  setUpCode,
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

  /// What the field has now, whether it is saved, hidden or being typed.
  String? get _valueCurrent => _unsavedEdit ?? _fieldValue?.getText();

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
      _isValueObscured &&
      (_pendingText ?? _fieldValue?.getText())?.isNotEmpty == true;

  /// Whether the user added this field.
  bool get _isCustom =>
      widget.commonField == null && widget.fieldType == FieldType.string;

  String get _label => widget.commonField?.displayName ?? widget.fieldKey.key;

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
        await copyValue();
        return false;
      },
      child: EntryFormPart(
        label: _label,
        onRename: _isCustom ? _askForName : null,
        leading: widget.onMove == null
            ? null
            : EntryFieldDragHandle(fieldKey: widget.fieldKey),
        trailing: SizedBox.square(
          dimension: 48,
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HighlightWidget(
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
              child: _buildEntryFieldEditor(),
            ),
            if (widget.fieldKey == _commonFields.password.key) ...[
              ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => _buildStrength(),
              ),
            ],
            if (_isCustom) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  FilterChip(
                    label: Text(loc.entryFormHideValue),
                    selected: _isProtected,
                    onSelected: (_) =>
                        _handleMenuEntrySelected(EntryAction.protect),
                  ),
                  ActionChip(
                    label: Text(loc.entryFormRemoveField),
                    onPressed: () =>
                        _handleMenuEntrySelected(EntryAction.delete),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  (String, PasswordRating?)? _rated;

  /// How hard the password is to guess, without showing it.
  Widget _buildStrength() {
    final password = _valueCurrent ?? CharConstants.empty;
    if (_rated?.$1 != password) {
      _rated = (password, PasswordRating.of(password));
    }
    final rating = _rated!.$2;
    if (rating == null) {
      return const SizedBox();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: PasswordStrengthDisplay(strength: rating, compact: true),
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

  Future<void> _askForName() async {
    final loc = AppLocalizations.of(context);
    final name = await SimplePromptDialog(
      title: loc.entryRenameFieldPromptTitle,
      labelText: loc.entryRenameFieldPromptLabel,
      initialValue: widget.fieldKey.key,
    ).show(context);
    if (mounted && name != null) {
      _renameField(name);
    }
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
      case EntryAction.setUpCode:
        widget.onSetUpCode?.call();
        break;
      case EntryAction.copyRawData:
        // only used by [_OtpEntryFieldState]
        throw UnsupportedError('Field does not support this action.');
      case EntryAction.rename:
        await _askForName();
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
          await Navigator.of(
            context,
            rootNavigator: true,
          ).push(AuthPassCloudAuthScreen.route());
        } else {
          await asyncRunTask(() async {
            if (!await mayCreateAddress(context) || !mounted) {
              return;
            }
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
      // A field of the user has a button for each of these.
      if (!_isCustom) ...[
        PopupMenuItem(
          value: EntryAction.rename,
          child: ListTile(
            leading: const Icon(AppIcons.edit),
            title: Text(loc.fieldRename),
          ),
        ),
      ],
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
        ),
      ),
      ...?_buildMenuEntriesAuthPassCloud(context),
      if (!_isCustom) ...[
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
      ],
      PopupMenuItem(
        value: EntryAction.show,
        child: ListTile(
          leading: const Icon(AppIcons.qrCode),
          title: Text(loc.fieldPresent),
        ),
      ),
    ];
  }

  @override
  Future<void> openUrl() => openEntryUrl(context, _valueCurrent!);

  @override
  Future<void> generatePassword() => _launchPasswordGenerator();

  Future<void> _generatePassword() async {
    context.events.trackEntryAction(EntryActionType.generatePassword);
    final appData = await Provider.of<AppDataBloc>(
      context,
      listen: false,
    ).load();
    if (!mounted) {
      return;
    }
    await _generatedPassword(appData.passwordRecipe.generate());
  }

  bool _isGeneratorOpen = false;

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
    if (_isGeneratorOpen) {
      return;
    }
    _isGeneratorOpen = true;
    // A form without changes starts again if the vault changes in the
    // background. Nobody would be left to take the password.
    final release = context.read<KdbxBloc>().holdBackgroundRefresh(
      widget.entry.file,
    );
    try {
      final password = await showPasswordGenerator(context);
      if (password != null && mounted) {
        await _generatedPassword(password);
        // From then on the form has changes, and holds it by itself.
        await WidgetsBinding.instance.endOfFrame;
      }
    } finally {
      _isGeneratorOpen = false;
      release();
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
      label: _label,
      trailing: [
        if (widget.fieldKey == _commonFields.password.key) ...[
          EntryGenerateButton(onPressed: generatePassword),
        ],
      ],
    );
  }

  Widget _buildStringEntryFieldEditor() {
    return SecretTextField(
      isSecret: _isSecret,
      child: StringEntryFieldEditor(
        onSaved: (_) => _saveEdit(),
        isProtected: _isProtected,
        label: _label,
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

  @override
  String get _label => AppLocalizations.of(context).entryCode;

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
      return InputDecorator(
        decoration: entryBoxDecoration(prefixIcon: const Icon(AppIcons.error)),
        child: Text(_code.errorText(AppLocalizations.of(context))),
      );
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
          if (widget.onSetUpCode != null) ...[
            PopupMenuItem(
              value: EntryAction.setUpCode,
              child: ListTile(
                leading: const Icon(AppIcons.edit),
                title: Text(loc.entryFormReplaceCode),
              ),
            ),
          ],
        ])
        .toList();
  }
}

/// Stands for a hidden value. Tapping it shows and edits the value.
class ObscuredEntryFieldEditor extends StatelessWidget {
  const ObscuredEntryFieldEditor({
    super.key,
    required this.onPressed,
    required this.label,
    this.trailing = const [],
  });

  final String label;
  final VoidCallback onPressed;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return EntryValueBox(
      trailing: [
        IconButton(
          icon: const Icon(AppIcons.visible),
          tooltip: loc.entryShowValue(label),
          onPressed: onPressed,
        ),
        ...trailing,
      ],
      child: MergeSemantics(
        child: Semantics(
          button: true,
          label: label,
          hint: loc.entryFieldProtected,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(12),
            child: const Padding(
              padding: EntryValueBox.padding,
              child: ExcludeSemantics(child: EntryHiddenValue()),
            ),
          ),
        ),
      ),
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
    required this.label,
    required this.fieldKey,
    required this.delegate,
  });

  final Key formFieldKey;
  final FocusNode focusNode;
  final CommonField? commonField;
  final String label;
  final KdbxKey fieldKey;
  final bool isProtected;
  final TextEditingController controller;
  final FormFieldSetter<String> onSaved;
  final FieldDelegate delegate;

  @override
  Widget build(BuildContext context) {
    final commonFields = Provider.of<CommonFields>(context);
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, child) => EntryValueBox(
        focusNode: focusNode,
        trailing: [
          if (isProtected && value.text.isNotEmpty) ...[
            // Without the focus it hides itself.
            ListenableBuilder(
              listenable: focusNode,
              builder: (context, _) => focusNode.hasFocus
                  ? IconButton(
                      icon: const Icon(AppIcons.hidden),
                      tooltip: loc.entryHideValue(label),
                      onPressed: focusNode.unfocus,
                    )
                  : const SizedBox(),
            ),
          ],
          if (fieldKey == commonFields.password.key) ...[
            EntryGenerateButton(onPressed: delegate.generatePassword),
          ],
          if (fieldKey == commonFields.url.key && value.text.isNotEmpty) ...[
            IconButton(
              tooltip: AuthPassShortcut.tooltip<OpenUrlIntent>(
                context,
                loc.actionOpenUrl,
              ),
              icon: const Icon(AppIcons.open),
              onPressed: delegate.openUrl,
            ),
          ],
        ],
        child: child!,
      ),
      child: MergeSemantics(
        child: Semantics(
          label: label,
          child: TextFormField(
            key: formFieldKey,
            minLines: fieldKey == commonFields.notes.key ? 3 : null,
            maxLines: null,
            focusNode: focusNode,
            style: isProtected
                ? AuthPassTheme.monoStyle
                : const TextStyle(fontFeatures: AuthPassTheme.exactCharacters),
            decoration: InputDecoration(
              border: InputBorder.none,
              contentPadding: EntryValueBox.padding,
              hintText: fieldKey == commonFields.title.key
                  ? loc.entryFormTitleHint
                  : null,
              // More lines would make the box higher, even with a title.
              hintMaxLines: 1,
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
        ),
      ),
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
    // The child has to stay at the same place in the tree, with and without
    // the highlight. Otherwise a text field gets a new semantics node, and
    // with it a new element on the web. The web engine of Flutter does not
    // give the text to that one. If the field has the focus, the engine then
    // reports the empty element as if somebody had deleted the text.
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        widget.child!,
        if (_decorationAnimation case final decoration?) ...[
          Positioned.fill(
            top: -4,
            bottom: -4,
            child: FadeTransition(
              opacity: _opacity,
              child: DecoratedBoxTransition(
                decoration: decoration,
                child: Center(child: widget.childOnHighlight),
              ),
            ),
          ),
        ],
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
