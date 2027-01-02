import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_passkey_switch.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/autofill/autofill_switch.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/entry_search.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/entry_code.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/screens/groups/group_sheet.dart';
import 'package:authpass/ui/screens/groups/selection_bar.dart';
import 'package:authpass/ui/screens/groups/tree_drag.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/ui/widgets/cloud_account_notice.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/long_press_menu.dart';
import 'package:authpass/ui/widgets/no_entry_selected.dart';
import 'package:authpass/ui/widgets/notice.dart';
import 'package:authpass/ui/widgets/offline_copy.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/ui/widgets/savefile/save_changed_files.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:authpass/ui/widgets/swipe_to_copy.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/cache_manager.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:built_collection/built_collection.dart';
import 'package:cached_network_image/cached_network_image.dart';
// import 'package:collection/collection.dart' show IterableExtension;
import 'package:diac_client/diac_client.dart';
import 'package:flinq/flinq.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('password_list');

class EntryViewModel implements Comparable<EntryViewModel> {
  EntryViewModel(this.entry, this.kdbxBloc)
    : label = entry.label,
      _sortedLabel = foldForSorting(entry.label ?? CharConstants.empty),
      groupNames = _createGroupNames(entry.parent),
      fileColor = kdbxBloc.fileForKdbxFile(entry.file).openedFile.color;

  static const websiteKey = KdbxKeyCommon.URL;

  final KdbxBloc kdbxBloc;
  final KdbxEntry entry;

  /// Scheme, host and port of the website, which is all the icon service gets
  /// to see. To open the website, use the field of the entry.
  late final String? website = _normalizeUrl();

  /// Read on demand, because only the entry details show it.
  late final EntryPasskey? passkey = EntryPasskey.of(entry);
  late final bool isFavorite = entry.isFavorite;
  final String? label;
  final String _sortedLabel;

  /// The heading above this in a sorted list, empty without a title.
  late final String section = sectionOf(_sortedLabel);

  /// First what doesn't start with a letter, last what has no title.
  late final int _sectionOrder = switch (section) {
    otherSection => 0,
    CharConstants.empty => 2,
    _ => 1,
  };

  final List<String> groupNames;
  final Color? fileColor;

  /// Prepared for [EntrySearch], which asks again for every letter typed. The
  /// first name is that of the vault, which no row shows.
  late final List<String> foldedGroupNames = groupNames
      .skip(1)
      .map(foldForSorting)
      .toList(growable: false);
  late final Map<KdbxKey, String> usualFields = EntrySearch.usualFields(entry);

  @NonNls
  static final _scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');
  @NonNls
  static final _hostLabel = RegExp(
    r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$',
  );
  static final _newline = RegExp('[\r\n]'); // NON-NLS

  // Reload can detach an entry while its editor is opening.
  static List<String> _createGroupNames(KdbxGroup? group) =>
      group?.breadcrumbs.map((e) => e.name.get()!).toList() ?? const [];

  @NonNls
  String? _normalizeUrl() {
    // Renaming a protected field to URL must never send the secret to the
    // website icon service, even when it happens to look like a hostname.
    final value = entry.getString(websiteKey);
    if (value is ProtectedValue) {
      return null;
    }
    final url = value?.getText()?.trim();
    if (url == null || url.isEmpty) {
      return null;
    }
    // An entry can list several sites. Only the first supplies the icon.
    final first = url.split(_newline).first;
    try {
      final uri = Uri.parse(_scheme.hasMatch(first) ? first : 'http://$first');
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        return null;
      }
      final port = uri.port;
      if (port < 1 || port > 65535 || !_isIconHost(uri.host)) {
        return null;
      }
      return '${uri.origin}/';
    } on FormatException {
      // Uri can defer parsing an overflowing port until it is read.
      return null;
    }
  }

  // Uri also accepts pasted notes as escaped hosts. Only send a dotted
  // hostname or a parsed IPv6 literal without a local zone identifier.
  @NonNls
  static bool _isIconHost(String host) {
    if (host.contains(':')) {
      return !host.contains('%');
    }
    return host.length <= 253 &&
        host.contains('.') &&
        host.split('.').every(_hostLabel.hasMatch);
  }

  @override
  int compareTo(EntryViewModel other) {
    if (entry == other.entry) {
      return 0;
    }
    return _sectionOrder
        .compareTo(other._sectionOrder)
        .unlessZero(() => _sortedLabel.compareTo(other._sortedLabel))
        .unlessZero(
          () => (label ?? CharConstants.empty).compareTo(
            other.label ?? CharConstants.empty,
          ),
        )
        .unlessZero(() => entry.uuid.uuid.compareTo(other.entry.uuid.uuid));
  }
}

extension on int {
  int unlessZero(int Function() cb) => this == 0 ? cb() : this;
}

/// Puts the icon and the text of other rows below those of the entries.
const _besideEntries = EdgeInsetsDirectional.only(start: 20, end: 24);

typedef OnEntrySelected =
    void Function(KdbxEntry entry, EntrySelectionType type);

class PasswordList extends StatelessWidget {
  const PasswordList({
    super.key,
    required this.onEntrySelected,
    this.selectedEntry,
    this.layout = MainLayout.phone,
  });

  static const routeSettings = RouteSettings(name: '/passwordList');

  final KdbxEntry? selectedEntry;
  final OnEntrySelected onEntrySelected;
  final MainLayout layout;

  @override
  Widget build(BuildContext context) {
    final kdbxBloc = Provider.of<KdbxBloc>(context);

    final streams = kdbxBloc.openedFilesKdbx.map(
      (file) => file.dirtyObjectsChanged,
    );
    if (streams.isEmpty) {
      Provider.of<Analytics>(context).events.trackPasswordListEmpty();
      final loc = AppLocalizations.of(context);
      return Container(
        color: Theme.of(context).colorScheme.surface,
        alignment: Alignment.center,
        child: PrimaryButton(
          onPressed: () {
            Navigator.of(
              context,
              rootNavigator: true,
            ).pushAndRemoveUntil(SelectFileScreen.route(), (_) => false);
          },
          child: Text(loc.openFile),
        ),
      );
    }
    return StreamBuilder<bool>(
      stream: Rx.merge(streams).map((x) => true),
      builder: (context, snapshot) {
        @NonNls
        final isAutofill =
            View.maybeOf(context)?.platformDispatcher.defaultRouteName ==
            '/autofill';
        return PasswordListContent(
          appData: context.watch<AppData>(),
          kdbxBloc: kdbxBloc,
          openedKdbxFiles: kdbxBloc.openedFilesKdbx,
          selectedEntry: selectedEntry,
          onEntrySelected: onEntrySelected,
          isAutofillSelector: isAutofill,
          // The content listens itself. Watching would sort all entries again
          // whenever a group in the tree opens.
          navigation: Provider.of<AppNavigation?>(context, listen: false),
          layout: layout,
        );
      },
    );
  }
}

enum EntrySelectionType {
  /// entry was highlighted (e.g. via search or up/down arrows) must not switch context.
  passiveHighlight,

  /// entry was actively selected by the user (e.g. via tap).
  activeOpen,
}

/// Limits a [PasswordListContent] to the logins one request from outside of
/// AuthPass may use. It then only offers to pick one of them, never to browse
/// other groups or to change anything.
class EntryPicker {
  EntryPicker(Iterable<KdbxEntry> entries, {required this.matches})
    : entries = Set.identity()..addAll(entries);

  final Set<KdbxEntry> entries;

  /// The logins saved for the requester, best first. They are listed until
  /// the person searches. Without any, all [entries] are.
  final List<KdbxEntry> matches;

  /// The search field, for whoever shows the list to put the cursor there.
  final searchFocus = FocusNode();

  void dispose() => searchFocus.dispose();
}

class PasswordListContent extends StatefulWidget {
  const PasswordListContent({
    super.key,
    required this.appData,
    required this.kdbxBloc,
    required this.openedKdbxFiles,
    required void Function(KdbxEntry entry, EntrySelectionType type)
    onEntrySelected,
    required this.isAutofillSelector,
    this.selectedEntry,
    this.picker,
    this.navigation,
    this.layout = MainLayout.phone,
  }) : _onEntrySelected = onEntrySelected;

  final AppData appData;
  final KdbxBloc kdbxBloc;
  final List<KdbxFile> openedKdbxFiles;

  @NonNls
  final bool isAutofillSelector;
  final void Function(KdbxEntry entry, EntrySelectionType type)
  _onEntrySelected;
  final KdbxEntry? selectedEntry;
  final EntryPicker? picker;

  /// Says which place this shows. Without it, all entries.
  final AppNavigation? navigation;
  final MainLayout layout;

  @override
  _PasswordListContentState createState() => _PasswordListContentState();
}

class _CancelSearchFilterAction extends Action<CancelSearchFilterIntent> {
  _CancelSearchFilterAction(this.state);

  final _PasswordListContentState state;

  @override
  bool isActionEnabled = false;

  void updateEnabled() {
    final isEnabled =
        state._isShown &&
        (state._filterQuery != null ||
            state._isSelecting ||
            (state.widget.picker == null && state._filterFocusNode.hasFocus));
    if (isActionEnabled != isEnabled) {
      isActionEnabled = isEnabled;
      notifyActionListeners();
    }
  }

  @override
  bool consumesKey(CancelSearchFilterIntent intent) {
    _logger.fine('_CancelSearchFilterAction.consumesKey() = $isActionEnabled');
    return isActionEnabled;
  }

  @override
  Object? invoke(CancelSearchFilterIntent intent) {
    if (state._filterQuery == null && state._isSelecting) {
      state.widget.navigation!.stopSelecting();
    } else {
      state._endSearch();
    }
    return null;
  }
}

class _PasswordListContentState extends State<PasswordListContent>
    with StreamSubscriberMixin, WidgetsBindingObserver, FutureTaskStateMixin {
  List<EntryViewModel>? _filteredEntries;

  String? get _filterQuery => __filterQuery;

  set _filterQuery(String? filterQuery) {
    __filterQuery = filterQuery;
    cancelSearchFilterAction.updateEnabled();
  }

  String? __filterQuery;
  final _filterTextEditingController = TextEditingController();
  late final FocusNode _filterFocusNode =
      widget.picker?.searchFocus ?? FocusNode();

  /// Whose entries are in [_allEntries].
  Place _place = const AllEntries();

  /// Whether a search goes on in the next place.
  bool _keepSearch = false;

  /// Whether another section hides the list.
  bool get _isShown =>
      widget.navigation == null ||
      widget.navigation!.section == AppSection.entries;

  /// Whether this only offers logins, and must not change anything.
  bool get _isReadOnly =>
      widget.isAutofillSelector ||
      widget.picker != null ||
      widget.navigation == null;

  bool get _isSelecting =>
      !_isReadOnly && widget.navigation?.isSelecting == true;

  IntentActionRegistration? _actionsRegistration;

  late final _CancelSearchFilterAction cancelSearchFilterAction =
      _CancelSearchFilterAction(this);

  List<EntryViewModel>? _allEntries;

  /// What a search goes through, which also covers the groups in a group.
  late List<EntryViewModel> _searchedEntries;

  AndroidAutofillRequest? _autofillRequest;

  bool get _isPopupPicker =>
      widget.isAutofillSelector &&
      (AndroidPopupSession.isPicker || _autofillRequest?.popupFields != null);

  /// The entry which was open when somebody went to another place. Delete
  /// doesn't mean it any more, even if it is in there as well.
  KdbxEntry? _leftBehind;

  Future<void> _selectEntry(KdbxEntry entry, EntrySelectionType type) async {
    _leftBehind = null;
    if (entry.isRemovedByMerge) {
      return;
    }
    if (widget.picker != null) {
      widget._onEntrySelected(entry, type);
      return;
    }
    if (widget.isAutofillSelector && type == EntrySelectionType.activeOpen) {
      await _fillAutofill(entry);
      return;
    }
    widget._onEntrySelected(entry, type);
    context.read<Analytics>().events.trackSelectEntry(type: type);
  }

  //  final _isolateRunner = IsolateRunner.spawn();

  /// Whether the phone lets AuthPass fill in logins.
  /// Null until asked, and on every other platform.
  bool? _autofillOn;
  bool? _dismissedAutofillSuggestion;

  /// Whether a vault has passkeys, but Android doesn't ask AuthPass for them.
  bool _passkeysUnused = false;
  bool? _dismissedPasskeySuggestion;

  /// Whether somebody still has to hear that Android can offer to save logins.
  bool _saveLoginsUndecided = false;

  @override
  void initState() {
    super.initState();
    _logger.finer('Initializing password list content.');
    //    _isolateRunner.then((runner) => runner.run(PasswordListFilterIsolateRunner.init, widget.entries)).then((result) {
    //      _logger.finer('Initializd filter isolate $result');
    //    });
    WidgetsBinding.instance.addObserver(this);
    _updateAllEntries();
    widget.navigation?.addListener(_navigated);
    _kdbxBloc.offlineCopies.addListener(_offlineCopiesChanged);
    AndroidPopupSession.offerSaveChanges.addListener(_updateAutofillPrefs);
    _filterFocusNode.addListener(cancelSearchFilterAction.updateEnabled);
    _updateAutofillPrefs();
    _updateAutofillMetadata();
    _updateDismissedBanners(widget.appData);
    if (widget.picker != null) {
      _cancelFilter();
    }
  }

  late final KdbxBloc _kdbxBloc = context.read<KdbxBloc>();

  void _offlineCopiesChanged() => setState(() {});

  void _updateDismissedBanners(AppData data) {
    _dismissedLocalFilesReady = true;
    setState(() {
      _dismissedLocalFiles = data.dismissedBackupLocalFiles;
      _dismissedAutofillSuggestion = data.dismissedAutofillSuggestion;
      _dismissedPasskeySuggestion = data.dismissedPasskeySuggestion;
    });
  }

  Future<void> _updateAutofillPrefs() async {
    if (AuthPassPlatform.isWeb) {
      return;
    }
    _autofillOn = await AutofillSwitch.isOn(context.read<KdbxBloc>());
    final offerSave = AndroidPopupSession.isLauncher
        ? await AndroidPopupSession.offerSave()
        : null;
    _saveLoginsUndecided =
        AndroidPopupSession.isLauncher &&
        offerSave == null &&
        // Android only asks for the service which fills logins.
        await AutofillService().hasEnabledAutofillServices;
    _logger.fine('autofill enabled: $_autofillOn');
    final passkeys = AndroidPopupSession.isLauncher
        ? await AndroidPopupSession.passkeyStatus()
        : null;
    _passkeysUnused =
        passkeys == false &&
        OpenPasskeys.isAnyIn(AndroidAutofillRequest.eligibleVaults(_kdbxBloc));
    if (!mounted) {
      return;
    }
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      final analytics = context.read<Analytics>();
      analytics.trackAutofillState(_autofillOn);
      if (AndroidPopupSession.isLauncher) {
        analytics.trackSetting(UsageSetting.offerSave, offerSave ?? false);
        analytics.trackSetting(UsageSetting.passkeyProvider, passkeys);
      }
    }
    setState(() {});
  }

  Future<void> _updateAutofillMetadata() async {
    if (!widget.isAutofillSelector) {
      return;
    }
    final request = await AndroidAutofillRequest.load();
    if (!mounted || request == null) {
      return;
    }
    _autofillRequest = request;
    if (request.isRefused) {
      // The list says so, and nothing in it can be filled.
      setState(() {});
      return;
    }
    if (_isPopupPicker) {
      // Only now do we know which fields the recipient needs.
      _updateAllEntries();
    }
    // Never seed a text search from a request, or replace a manual search
    // that started while Android was resolving the caller.
    if (_filteredEntries != null) {
      return;
    }
    final matches = request.rank(_allEntries!, (item) => item.entry);
    if (matches.isNotEmpty) {
      _autofillMatchedByUrl = true;
      _showFilteredEntries(CharConstants.empty, matches);
    }
    context.read<Analytics>().events.trackAutofillFilter(
      matched: matches.isNotEmpty,
    );
    // Somebody already chose this login in an old suggestion. The list stays
    // behind the question, for choosing another one.
    if (request.tappedLogin(widget.kdbxBloc) case final entry?) {
      await _fillAutofill(entry);
    }
  }

  Future<void> _fillAutofill(KdbxEntry entry) async {
    final analytics = context.read<Analytics>();
    if (await _autofillRequest?.fill(
          context,
          entry,
          context.read<CommonFields>(),
          analytics.trackAutofillOutcome,
        ) ==
        true) {
      analytics.events.trackAutofillSelect();
    }
  }

  /// Whether the list currently shows url matches rather than a text search.
  bool _autofillMatchedByUrl = false;

  void _navigated() {
    final navigation = widget.navigation!;
    cancelSearchFilterAction.updateEnabled();
    if (navigation.takeEntryToOpen() case final entry?) {
      _selectEntry(entry, EntrySelectionType.activeOpen);
    }
    if (!navigation.isSelecting) {
      _selectionStart = null;
    } else if (!_wasSelecting && View.of(context).viewInsets.bottom > 0) {
      // The keyboard of the search covers what can be done with the selection.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _wasSelecting = navigation.isSelecting;
    if (navigation.place == _place) {
      // Another section hides the list, or shows it again.
      setState(() {});
      return;
    }
    _leftBehind = widget.selectedEntry;
    if (!_keepSearch) {
      _cancelFilter();
    }
    _keepSearch = false;
    _updateAllEntries();
    if (_scrollController case final controller? when controller.hasClients) {
      controller.jumpTo(0);
    }
  }

  /// Somebody who searches chooses where, so the search goes on there.
  Future<void> _choosePlace() async {
    _keepSearch = _isSearching;
    await showPlaces(context, readOnly: widget.isAutofillSelector);
    _keepSearch = false;
    if (mounted && _isSearching) {
      _updateFilterQuery(_filterQuery!);
    }
  }

  void _searchEverywhere() {
    _keepSearch = true;
    widget.navigation!.go(const AllEntries());
    _updateFilterQuery(_filterQuery!);
  }

  void _updateAllEntries() {
    final watch = Stopwatch()..start();
    final files = widget.openedKdbxFiles;
    var place = widget.navigation?.place ?? const AllEntries();
    if (!place.isIn(files)) {
      place = const AllEntries();
    }
    if (widget.navigation?.hasMissing(files) == true) {
      // Tells the others, which is not possible while the list is built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.navigation?.leaveMissing(widget.openedKdbxFiles);
        }
      });
    }
    _place = place;
    _allEntries = _viewModels(place.entries(files));
    _searchedEntries = place is GroupPlace && !place.isVault
        ? _viewModels(place.searched(files))
        : _allEntries!;
    // Rebuild active results from the new view models. Replaying a search
    // through _showFilteredEntries would navigate during a widget rebuild.
    if (_autofillMatchedByUrl) {
      _filteredEntries = widget.picker == null
          ? _autofillRequest!.rank(_allEntries!, (e) => e.entry)
          : _pickerMatches();
    } else if (_filteredEntries != null) {
      final query = _filterQuery;
      _filteredEntries = query == null || query.isEmpty
          ? _allEntries
          : _searchFor(query).filter(_searchedEntries);
    }
    watch.stop();
    _logger.finer(
      'Rebuilding PasswordList. (${_allEntries!.length} entries)'
      ' ${watch.elapsedMilliseconds}ms',
    );
    setState(() {});
  }

  /// The entries of a place which can be used here, in their order.
  List<EntryViewModel> _viewModels(Iterable<KdbxEntry> entries) {
    if (widget.picker case final picker?) {
      entries = entries.where(picker.entries.contains);
    }
    if (widget.isAutofillSelector) {
      final fields = _autofillRequest?.popupFields;
      final files = AndroidAutofillRequest.eligibleVaults(
        widget.kdbxBloc,
      ).toSet();
      // A selected group supplies its own entries regardless of the file list.
      entries = entries.where(
        (entry) =>
            files.contains(entry.file) &&
            (!_isPopupPicker ||
                (fields != null &&
                    AndroidAutofillRequest.canSuggest(entry, fields))),
      );
    }
    final models = entries.map<EntryViewModel>(
      (e) => EntryViewModel(e, widget.kdbxBloc),
    );
    // Two copies of a database hold the same logins, maybe with different
    // websites. A picker must not leave out the one that matches.
    final Iterable<EntryViewModel> allEntries = widget.picker != null
        ? (models.toList()..sort())
        : SplayTreeSet<EntryViewModel>.from(
            models,
            (EntryViewModel a, EntryViewModel b) => a.compareTo(b),
          );
    return allEntries.toList(growable: false);
  }

  @override
  void didUpdateWidget(PasswordListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appData != widget.appData) {
      _updateDismissedBanners(widget.appData);
    }
    if (widget.picker != null &&
        oldWidget.selectedEntry != widget.selectedEntry) {
      _showSelected();
    }
    if (oldWidget.navigation != widget.navigation) {
      oldWidget.navigation?.removeListener(_navigated);
      widget.navigation?.addListener(_navigated);
    }
    if (oldWidget.openedKdbxFiles != widget.openedKdbxFiles) {
      _updateAllEntries();
    }
  }

  void _selectAllFilter() =>
      _filterTextEditingController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _filterTextEditingController.text.length,
      );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _logger.finer('didChangeAppLifecycleState($state)');
    if (state == AppLifecycleState.resumed) {
      setState(() {
        _selectAllFilter();
      });
      // Coming back from Settings is how this gets switched on when the system
      // would not ask in place — on iOS before 18, and on android always. The
      // banner has to notice, or it sits there contradicting what the user just
      // did.
      _updateAutofillPrefs();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    subscriptions.cancelSubscriptions();
    final shortcuts = Provider.of<KeyboardShortcutEvents>(context);
    _actionsRegistration?.dispose();
    _actionsRegistration = shortcuts.registerActions({
      SearchIntent: CallbackAction(
        onInvoke: (intent) {
          widget.navigation?.showSection(AppSection.entries);
          _selectAllFilter();
          WidgetsBinding.instance
            ..addPostFrameCallback((_) {
              if (mounted) {
                _filterFocusNode.requestFocus();
              }
            })
            ..ensureVisualUpdate();
          return null;
        },
      ),
      NewEntryIntent: CallbackAction<NewEntryIntent>(
        onInvoke: (intent) => _addEntry(intent.fillIn),
      ),
      MoveUpIntent: CallbackAction(onInvoke: (intent) => _selectNextEntry(-1)),
      MoveDownIntent: CallbackAction(onInvoke: (intent) => _selectNextEntry(1)),
      // CancelSearchFilterIntent:
      //     CallbackAction(onInvoke: (intent) => _cancelFilter()),
      CancelSearchFilterIntent: cancelSearchFilterAction,
      RenameGroupIntent: OutsideTextFieldAction<RenameGroupIntent>(
        isPossible: () => !_isReadOnly && _editableGroup != null,
        onInvoke: (_) =>
            GroupActions.of(context).startRenaming(_editableGroup!),
      ),
      TrashIntent: OutsideTextFieldAction<TrashIntent>(
        isPossible: () => _markedObjects.isNotEmpty,
        onInvoke: (_) => _trashMarked(),
      ),
      UndoChangeIntent: OutsideTextFieldAction<UndoChangeIntent>(
        isPossible: () => !_isReadOnly && GroupActions.of(context).canUndo,
        onInvoke: (_) => GroupActions.of(context).undoLast(),
      ),
    });
  }

  /// The group which the list shows, if it can be changed.
  KdbxGroup? get _editableGroup => switch (_place) {
    GroupPlace(:final group) when GroupActions.canEdit(group) => group,
    _ => null,
  };

  /// What the keys work with: what is selected, or else the highlighted entry
  /// of the list.
  List<KdbxObject> get _markedObjects {
    final entry = widget.selectedEntry;
    return _isReadOnly
        ? const []
        : _isSelecting
        ? widget.navigation!.selection.toList()
        : [
            if (entry != null &&
                entry != _leftBehind &&
                widget.navigation!.hasUnsavedEdit?.call() != true &&
                (_filteredEntries ?? _allEntries!).any(
                  (vm) => vm.entry == entry,
                )) ...[
              entry,
            ],
          ];
  }

  void _trashMarked() {
    final objects = _markedObjects;
    final actions = GroupActions.of(context);
    if (objects.every((object) => object.isInRecycleBin())) {
      unawaited(actions.deleteForGood(objects));
    } else {
      actions.trash(objects);
    }
  }

  /// The rows of the list which can be selected, in their order.
  List<KdbxObject> get _selectable => [
    ..._subgroups,
    ...(_filteredEntries ?? _allEntries!).map((vm) => vm.entry),
  ];

  List<KdbxGroup> get _subgroups => switch (_place) {
    final GroupPlace place when !_isSearching && widget.picker == null =>
      place.subgroups,
    _ => const [],
  };

  bool _wasSelecting = false;

  /// What was selected last, where a click with Shift starts from.
  KdbxObject? _selectionStart;

  /// Whether a click on [object] selects it, instead of opening it.
  bool _clickSelects(KdbxObject object) {
    if (_isReadOnly) {
      return false;
    }
    final navigation = widget.navigation!;
    final keyboard = HardwareKeyboard.instance;
    final platform = Theme.of(context).platform;
    final isApple =
        platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
    final open = widget.selectedEntry;
    if (keyboard.isShiftPressed) {
      final rows = _selectable;
      // What was open or clicked before can be in another group.
      final start = [_selectionStart, open, object].nonNulls.firstWhere(
        rows.contains,
        orElse: () => object,
      );
      final from = rows.indexOf(start);
      final to = rows.indexOf(object);
      navigation.select(
        from < 0 ? [object] : rows.sublist(min(from, to), max(from, to) + 1),
      );
      _selectionStart = start;
      return true;
    }
    if (isApple ? keyboard.isMetaPressed : keyboard.isControlPressed) {
      _selectionStart = object;
      if (!_isSelecting &&
          open != null &&
          open != object &&
          _selectable.contains(open)) {
        // It looks selected already.
        navigation.select([open, object]);
      } else {
        navigation.toggleSelected(object);
      }
      return true;
    }
    if (_isSelecting) {
      _selectionStart = object;
      navigation.toggleSelected(object);
      return true;
    }
    return false;
  }

  /// What a mouse takes along from the row of [object].
  List<KdbxObject> _draggedWith(KdbxObject object) {
    if (_isReadOnly) {
      return const [];
    }
    final selection = widget.navigation!.selection;
    return selection.contains(object)
        ? TreeChange.topmost(selection)
        : [object];
  }

  @Deprecated('was only a workaround needed for manual shortcut handling')
  // ignore: unused_element
  bool _isFocusInForeignTextField() {
    final widget =
        WidgetsBinding.instance.focusManager.primaryFocus?.context?.widget;
    if (widget == null) {
      return false;
    }
    if (widget is EditableText) {
      if (widget.controller == _filterTextEditingController) {
        return false;
      }
      return true;
    }
    return false;
  }

  // Only a picker marks and scrolls to the highlighted login.
  final _selectedKey = GlobalKey();
  ScrollController? _scrollController;

  /// Picks the highlighted login. Never one the person can't see.
  void _pickSelected() {
    // Return can follow a letter or an arrow key before the list shows their
    // result. Look at the next frame instead of the last one.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) {
          _pickShown();
        }
      })
      ..ensureVisualUpdate();
  }

  void _pickShown() {
    final entry = widget.selectedEntry;
    if (entry == null) {
      return;
    }
    final row = _selectedKey.currentContext;
    if (row == null) {
      _showSelected();
      return;
    }
    final box = row.findRenderObject()!;
    final viewport = RenderAbstractViewport.of(box);
    final pixels = Scrollable.of(row).position.pixels;
    if (pixels <= viewport.getOffsetToReveal(box, 0).offset &&
        pixels >= viewport.getOffsetToReveal(box, 1).offset) {
      _selectEntry(entry, EntrySelectionType.activeOpen);
    } else {
      _showSelected();
    }
  }

  void _showSelected({int attempts = 3}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (_selectedKey.currentContext case final row?) {
        for (final edge in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          unawaited(Scrollable.ensureVisible(row, alignmentPolicy: edge));
        }
      } else if (_scrollController case final controller?
          when controller.hasClients && attempts > 0) {
        // The list only builds rows near the visible ones. Jump to about the
        // right place, then look again.
        final entries = _filteredEntries ?? _allEntries!;
        final idx = entries.indexWhere((a) => a.entry == widget.selectedEntry);
        if (idx < 0) {
          return;
        }
        final position = controller.position;
        final height = position.viewportDimension;
        final end = position.maxScrollExtent;
        controller.jumpTo(
          ((end + height) * idx / entries.length - height / 2).clamp(0.0, end),
        );
        _showSelected(attempts: attempts - 1);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Whether the list has a heading for every letter. Only its usual order is
  /// that of the letters.
  bool get _showsSections =>
      _place is AllEntries &&
      widget.picker == null &&
      (_filteredEntries == null || identical(_filteredEntries, _allEntries));

  /// What stands above the first letter. These entries are also below their
  /// letter, where somebody may look for them.
  List<EntryViewModel> _favorites() => [
    if (_showsSections) ...[..._allEntries!.where((e) => e.isFavorite)],
  ];

  /// Which row of the entries was selected last, because a favorite has two.
  int? _selectedRow;

  void _selectNextEntry(int next) {
    final entries = [..._favorites(), ...(_filteredEntries ?? _allEntries!)];
    if (entries.isEmpty) {
      return;
    }
    _openedBySearch = null;
    final selectedRow = _selectedRow;
    final idx =
        selectedRow != null &&
            selectedRow < entries.length &&
            entries[selectedRow].entry == widget.selectedEntry
        ? selectedRow
        : entries.indexWhere((a) => a.entry == widget.selectedEntry);
    // right now we ignore the fact that the user might select a list item which is not in view.
    // https://github.com/flutter/flutter/issues/12319
    if (idx < 0) {
      _selectedRow = 0;
      _selectEntry(entries.first.entry, EntrySelectionType.passiveHighlight);
    } else if (widget.picker != null) {
      _selectEntry(
        entries[(idx + next).clamp(0, entries.length - 1)].entry,
        EntrySelectionType.passiveHighlight,
      );
    } else {
      // new Index, modulo entry length to make sure we wrap around the end..
      final newIndex = (idx + next) % entries.length;
      _selectedRow = newIndex;
      _selectEntry(
        entries[newIndex].entry,
        EntrySelectionType.passiveHighlight,
      );
    }
  }

  @override
  void dispose() {
    _logger.info('Disposing isolate runner.');
    //    _isolateRunner.then<void>((runner) => runner.close());
    _filterFocusNode.removeListener(cancelSearchFilterAction.updateEnabled);
    if (widget.picker == null) {
      _filterFocusNode.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    widget.navigation?.removeListener(_navigated);
    _kdbxBloc.offlineCopies.removeListener(_offlineCopiesChanged);
    AndroidPopupSession.offerSaveChanges.removeListener(_updateAutofillPrefs);
    _actionsRegistration?.dispose();
    super.dispose();
  }

  /// Says where this is, above the search.
  AppBar _buildPlaceAppBar(BuildContext context) {
    final kdbxBloc = context.watch<KdbxBloc>();
    final isDirty = kdbxBloc.openedFiles.entries.any(
      (element) =>
          element.key.supportsWrite && element.value.kdbxFile.hasChangesToSave,
    );
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final navigation = widget.navigation;
    final place = _place;
    final showsTree = widget.layout == MainLayout.panel;
    final canGoBack =
        !showsTree &&
        navigation != null &&
        navigation.canGoBack &&
        place is! AllEntries;
    final title = Text(
      // The tree already has the name of the vault.
      showsTree && place is AllEntries
          ? loc.placeAllEntries
          : place.name(loc, kdbxBloc.openedFiles),
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final lineHeight = MediaQuery.textScalerOf(context).scale(24);
    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: false,
      titleSpacing: canGoBack ? 0 : 8,
      scrolledUnderElevation: 0,
      leading: canGoBack ? BackButton(onPressed: navigation.back) : null,
      title: showsTree || navigation == null
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Flexible(child: title),
                  if (showsTree) ...[
                    const SizedBox(width: 8),
                    Text(
                      _searchedEntries.length.toString(),
                      semanticsLabel: loc.placeEntryCount(
                        _searchedEntries.length,
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            )
          : PlaceTitle(
              title: title,
              tooltip: loc.placesShow,
              onTap: _choosePlace,
            ),
      actions: [
        if (isDirty) ...[
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(AppIcons.save),
              tooltip: loc.saveButtonLabel,
              onPressed: () => saveChangedFiles(context),
            ),
          ),
        ],
        if (widget.layout == MainLayout.phone) ...[
          IconButton(
            icon: const Icon(AppIcons.lock),
            tooltip: loc.lockFiles,
            onPressed: () => lockVaults(context),
          ),
        ],
        if (_menuGroup case final group?) ...[
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(AppIcons.more),
              tooltip: loc.groupMenu(
                GroupPlace(group).name(loc, kdbxBloc.openedFiles),
              ),
              onPressed: () => GroupActions.of(
                context,
              ).showGroupMenu(group, menuPositionOf(context)),
            ),
          ),
        ],
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(max(48, lineHeight + 24) + 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: _buildSearchField(context),
        ),
      ),
    );
  }

  /// The group or the vault whose menu is above the list.
  KdbxGroup? get _menuGroup {
    if (_isReadOnly) {
      return null;
    }
    return switch (_place) {
      // An empty trash has nothing to offer.
      GroupPlace(:final group)
          when group == group.file.recycleBin &&
              group.groups.isEmpty &&
              group.entries.isEmpty =>
        null,
      GroupPlace(:final group) => group,
      AllEntries() => widget.openedKdbxFiles.singleOrNull?.body.rootGroup,
      Favorites() => null,
    };
  }

  Widget _buildSearchField(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final place = _place;
    final keys = NoEntrySelected.hasKeyboard(theme.platform)
        ? shortcutsFor(theme.platform)
              .where((shortcut) => shortcut.intent is SearchIntent)
              .firstOrNull
              ?.keysLabel(context)
        : null;
    return TextField(
      focusNode: _filterFocusNode,
      controller: _filterTextEditingController,
      textInputAction: TextInputAction.search,
      onChanged: (newQuery) {
        AndroidPopupSession.userEdit();
        _updateFilterQuery(newQuery);
      },
      decoration: InputDecoration(
        filled: true,
        hintText: place is AllEntries
            ? loc.searchHint
            : loc.searchInPlace(
                place.name(loc, widget.kdbxBloc.openedFiles),
              ),
        hintMaxLines: 1,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        prefixIcon: const Icon(AppIcons.search),
        suffixIcon: _isSearching
            ? IconButton(
                icon: const Icon(AppIcons.close, size: 20),
                tooltip: loc.searchClear,
                onPressed: _endSearch,
              )
            : keys == null
            ? null
            : ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Align(
                    widthFactor: 1,
                    child: Text(
                      keys,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// Whether the list shows what somebody searched for.
  bool get _isSearching => _filterQuery?.isNotEmpty == true;

  /// Android asks the search first, even while the keyboard is open, because
  /// the search started later.
  void _backFromSearch() {
    if (_filterFocusNode.hasFocus && View.of(context).viewInsets.bottom > 0) {
      _filterFocusNode.unfocus();
    } else {
      _endSearch();
    }
  }

  void _endSearch() {
    _cancelFilter();
    if (widget.picker == null) {
      _filterFocusNode.unfocus();
    }
  }

  List<EntryViewModel> _pickerMatches() {
    final listed = Map<KdbxEntry, EntryViewModel>.identity()
      ..addEntries(_allEntries!.map((item) => MapEntry(item.entry, item)));
    return [
      for (final entry in widget.picker!.matches) ...[
        ?listed[entry],
      ],
    ];
  }

  void _showAllLogins() {
    setState(() {
      _autofillMatchedByUrl = false;
      _filterTextEditingController.clear();
      _filterQuery = CharConstants.empty;
      _filteredEntries = _allEntries;
    });
    _filterFocusNode.requestFocus();
  }

  void _cancelFilter() {
    if (widget.picker != null) {
      // There is no other list to go back to, so start over.
      final matches = _pickerMatches();
      setState(() {
        _autofillMatchedByUrl = matches.isNotEmpty;
        _filterTextEditingController.clear();
        _filterQuery = CharConstants.empty;
        _filteredEntries = matches.isEmpty ? _allEntries : matches;
      });
      return;
    }
    _openedBySearch = null;
    setState(() {
      _autofillMatchedByUrl = false;
      _filterTextEditingController.clear();
      _filterQuery = null;
      _filteredEntries = null;
    });
  }

  AppBar _buildPickerAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final canGoBack =
        _filterQuery?.isNotEmpty == true ||
        (!_autofillMatchedByUrl && _pickerMatches().isNotEmpty);
    return AppBar(
      backgroundColor: theme.colorScheme.surfaceContainer,
      leading: canGoBack
          ? IconButton(
              icon: const Icon(AppIcons.back),
              onPressed: () {
                _cancelFilter();
              },
            )
          : const Icon(AppIcons.search),
      title: Theme(
        data: theme,
        child: TextField(
          style: theme.textTheme.titleLarge,
          focusNode: _filterFocusNode,
          controller: _filterTextEditingController,
          onChanged: (newQuery) async {
            AndroidPopupSession.userEdit();
            _updateFilterQuery(newQuery);
          },
          // Keep the cursor here if Return finds nothing to pick.
          onEditingComplete: _pickSelected,
          autofocus: true,
          decoration: InputDecoration(
            hintText: loc.searchHint,
            border: InputBorder.none,
            hintStyle: theme.inputDecorationTheme.hintStyle,
          ),
        ),
      ),
    );
  }

  EntrySearch _searchFor(String query) =>
      EntrySearch(query, fields: widget.appData.searchFields);

  int _updateFilterQuery(String newQuery) {
    if (newQuery.isEmpty) {
      _cancelFilter();
      return (_filteredEntries ?? _allEntries!).length;
    }
    // a text search replaces whatever the url matcher put on screen.
    _autofillMatchedByUrl = false;
    final entries = _searchFor(newQuery).filter(_searchedEntries);
    if (!mounted) {
      _logger.severe(
        'No longer mounted after updating filter query.',
        null,
        StackTrace.current,
      );
      return 0;
    }
    return _showFilteredEntries(newQuery, entries);
  }

  /// What the search opened last, instead of the user. It makes way for a
  /// better result.
  KdbxEntry? _openedBySearch;

  int _showFilteredEntries(String query, List<EntryViewModel> entries) {
    setState(() {
      _filterQuery = query;
      _filteredEntries = entries;
      if (_filteredEntries!.isNotEmpty &&
          (widget.picker != null ||
              widget.selectedEntry == null ||
              widget.selectedEntry == _openedBySearch ||
              !_filteredEntries!
                  .map((e) => e.entry)
                  .contains(widget.selectedEntry))) {
        final best = _filteredEntries!.first.entry;
        _openedBySearch = best;
        _selectEntry(best, EntrySelectionType.passiveHighlight);
        //                  // TODO this looks a bit like a workaround. But on MacOS we lose focus when
        //                  //      we show another password entry.
        //                  WidgetsBinding.instance.addPostFrameCallback((_) {
        //                    _filterFocusNode.requestFocus();
        //                  });
      }
    });
    if (widget.picker != null) {
      _showSelected();
    }
    return entries.length;
  }

  List<Widget>? _buildAutofillListPrefix() {
    if (!widget.isAutofillSelector) {
      _logger.info(
        'not autofill: ${View.maybeOf(context)?.platformDispatcher.defaultRouteName}',
      );
      return null;
    }
    final loc = AppLocalizations.of(context);

    final target = _autofillRequest?.matchTarget;
    return [
      Padding(
        padding: const EdgeInsets.all(8.0),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text.rich(
              TextSpan(
                text: _autofillRequest?.isRefused ?? false
                    ? loc.autofillEmbeddedRefused
                    : loc.autofillPrompt,
                children: [
                  if (_autofillMatchedByUrl && target != null) ...[
                    TextSpan(text: Nls.NL + loc.autofillMatchPrefix + Nls.SP),
                    TextSpan(
                      text: target,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget>? _buildListPrefix() {
    final kdbxBloc = Provider.of<KdbxBloc>(context);
    final unsupportedWrite = kdbxBloc.openedFilesWithSources.firstOrNullWhere(
      (f) => f.value.hasChangesToSave && !f.key.supportsWrite,
    );
    if (unsupportedWrite == null) {
      return null;
    }
    return [UnsupportedWrite(source: unsupportedWrite.key)];
  }

  BuiltList<String>? _dismissedLocalFiles;
  bool _dismissedLocalFilesReady = false;

  /// Whether [SetupCard] takes care of this vault, instead of the notices.
  bool _isSetUpHere(FileSource source) =>
      widget.appData.recentFileByUuid(source.uuid)?.setup != null;

  bool get _hasSetup => context.watch<KdbxBloc>().openedFilesWithSources.any(
    (file) => _isSetUpHere(file.key),
  );

  List<Widget>? _buildBackupWarningBanners() {
    final kdbxBloc = context.watch<KdbxBloc>();
    final loc = AppLocalizations.of(context);
    final localFiles = kdbxBloc.openedFilesWithSources.where(
      (e) => e.key is FileSourceLocal,
    );
    final localFiles3 = localFiles
        .where(
          (file) =>
              file.value.body.rootGroup
                  .getAllGroups()
                  .where((element) => element != file.value.recycleBin)
                  .expand((element) => element.getAllEntries())
                  .length >=
              3,
        )
        .where(
          (element) =>
              !(_dismissedLocalFiles?.contains(element.key.uuid) ?? false),
        )
        .where((file) => !_isSetUpHere(file.key));
    if (localFiles3.isNotEmpty && _dismissedLocalFilesReady) {
      final file = localFiles3.first;
      final analytics = context.watch<Analytics>();
      analytics.events.trackBackupBanner(BannerAction.shown);
      return [
        Notice(
          icon: AppIcons.localFile,
          text: loc.backupWarningMessage(file.key.displayName),
          action: SaveFileAsDialogButton(
            file: kdbxBloc.fileForFileSource(file.key)!,
            onSave: (saveFuture) {
              asyncRunTask((progress) async {
                await saveFuture;
                analytics.events.trackBackupBanner(BannerAction.saved);
              }, label: loc.saving);
            },
            child: Text(loc.backupButton),
          ),
          dismissText: loc.dismissBackupButton,
          onDismiss: () {
            analytics.events.trackBackupBanner(BannerAction.dismissed);
            context.read<AppDataBloc>().update(
              (builder, data) => builder.dismissedBackupLocalFiles =
                  data.dismissedBackupLocalFiles?.toBuilder() ??
                        BuiltList<String>().toBuilder()
                    ..add(file.key.uuid),
            );
          },
        ),
      ];
    }
    return null;
  }

  List<Widget>? _buildAutofillSuggestBanners() {
    // Two platforms, one banner. Android asks its own autofill service whether
    // it is the current one; iOS asks whether the credential provider is
    // switched on in Settings — the same question, and until it is answered
    // yes, autofill silently does nothing on either.
    // Both compare against a value that is null until asked, so neither shows
    // the banner before the answer is in.
    if (_autofillOn ?? true) {
      return null;
    }
    if (_dismissedAutofillSuggestion == true || _hasSetup) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    final analytics = context.watch<Analytics>();
    return [
      Notice(
        icon: AppIcons.autofill,
        text: loc.enableAutofillSuggestionBanner,
        dismissText: loc.dismissAutofillSuggestionBannerButton,
        onDismiss: () async {
          await context.read<AppDataBloc>().update((builder, data) {
            builder.dismissedAutofillSuggestion = true;
          });
          analytics.events.trackAutofillBanner(BannerAction.dismissed);
        },
        action: TextButton(
          onPressed: () async {
            await AutofillSwitch.turnOn(context);
            await _updateAutofillPrefs();
            analytics.events.trackAutofillBanner(BannerAction.saved);
          },
          child: Text(
            AndroidPopupSession.isLauncher
                ? loc.androidAutofillSetup
                : loc.enableAutofillSuggestionBannerButton,
          ),
        ),
      ),
    ];
  }

  /// A new vault gets its own hints from [SetupCard], but none about this.
  List<Widget>? _buildPasskeySuggestBanner() {
    if (!_passkeysUnused || _dismissedPasskeySuggestion == true) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    return [
      Notice(
        icon: AppIcons.key,
        text: loc.passkeySuggestion,
        dismissText: loc.passkeySuggestionDismiss,
        onDismiss: () => context.read<AppDataBloc>().update(
          (builder, data) => builder.dismissedPasskeySuggestion = true,
        ),
        action: TextButton(
          onPressed: () async {
            await AndroidPasskeySwitch.change(context, enable: true);
            // The vault can lock while the settings of Android are open.
            if (mounted) {
              await _updateAutofillPrefs();
            }
          },
          child: Text(loc.passkeySuggestionAction),
        ),
      ),
    ];
  }

  /// Only once, and only for whoever fills logins with AuthPass. To dismiss it
  /// is no choice, so that a later version can still turn it on.
  List<Widget>? _buildSaveLoginsNotice() {
    if (!_saveLoginsUndecided || widget.appData.dismissedSaveLogins == true) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    return [
      Notice(
        icon: AppIcons.save,
        text: loc.androidOfferSaveNotice,
        dismissText: loc.dismissAutofillSuggestionBannerButton,
        onDismiss: () => context.read<AppDataBloc>().update(
          (builder, data) => builder.dismissedSaveLogins = true,
        ),
        action: TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            if (!await AndroidPopupSession.setOfferSave(true)) {
              messenger.showSnackBar(
                SnackBar(content: Text(loc.androidOfferSaveFailed)),
              );
            }
          },
          child: Text(loc.androidOfferSaveTurnOn),
        ),
      ),
    ];
  }

  /// What to say while there is nothing in the list.
  List<String> _emptyTexts(AppLocalizations loc) {
    if (widget.isAutofillSelector || widget.picker != null) {
      return [loc.autofillSearchEmpty];
    }
    if (_isSearching) {
      return [
        loc.searchNoResults,
        if (widget.appData.searchFields == null) ...[loc.searchNotHidden],
      ];
    }
    return switch (_place) {
      GroupPlace(:final group) when group == group.file.recycleBin => [
        if (group.groups.isEmpty) ...[loc.trashIsEmpty],
      ],
      GroupPlace(subgroups: []) => [loc.placeGroupEmpty],
      Favorites() => [loc.placeFavoritesEmpty],
      _ => const [],
    };
  }

  /// Rows after the entries.
  List<Widget> _buildListSuffix(AppLocalizations loc) => [
    if (_autofillMatchedByUrl) ...[
      ListTile(
        contentPadding: _besideEntries,
        horizontalTitleGap: 14,
        leading: const SizedBox(
          width: 40,
          child: Icon(AppIcons.search),
        ),
        title: Text(loc.chromeSearch),
        onTap: _showAllLogins,
      ),
    ] else if (_isSearching &&
        widget.navigation != null &&
        _place is! AllEntries) ...[
      ListTile(
        contentPadding: _besideEntries,
        horizontalTitleGap: 14,
        leading: const SizedBox(
          width: 40,
          child: Icon(AppIcons.search),
        ),
        title: Text(loc.searchEverywhere),
        onTap: _searchEverywhere,
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => widget.isAutofillSelector
      ? _build(context, null)
      : SetupProgressBuilder(
          builder: (context, vaults) => _build(context, SetupCard.next(vaults)),
        );

  /// With the [setup] of a new vault, if there is anything to suggest.
  Widget _build(BuildContext context, SetupCard? setup) {
    final entries = _filteredEntries ?? _allEntries!;
    final picking = widget.picker != null;
    // Whoever searches or went to a group wants to see what is there.
    final showSuggestions = !picking && !_isSearching && _place is AllEntries;
    final offlineCopies = _isReadOnly || _isSearching
        ? const <FileSourceCloudStorage, OfflineCopy>{}
        : _kdbxBloc.offlineCopies.value;
    // Otherwise it is beside the list.
    final setupCard = showSuggestions && widget.layout == MainLayout.phone
        ? setup
        : null;
    final cloud = showSuggestions && !widget.isAutofillSelector
        ? context.watch<AuthPassCloudBloc>()
        : null;
    final accountNotice = cloud == null
        ? null
        : CloudAccountNotice.waiting(cloud, widget.appData, widget.navigation);
    final addressNotice = cloud == null
        ? null
        : CloudAccountNotice.ownAddress(
            cloud,
            widget.appData,
            widget.navigation,
          );
    final listPrefix = [
      // One thing at a time, and most of the others need a connection.
      if (accountNotice != null) ...[
        accountNotice,
      ] else if (offlineCopies.isNotEmpty) ...[
        OfflineCopyNotice(copies: offlineCopies),
      ] else if (addressNotice != null) ...[
        addressNotice,
      ] else if (setupCard != null) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: setupCard,
        ),
      ] else if (showSuggestions) ...[
        if (AndroidPopupSession.isLauncher) ...[
          ...?_buildBackupWarningBanners(),
          // One of them at a time. Turning on AutoFill turns on passkeys, too.
          ...?_buildAutofillSuggestBanners() ??
              _buildPasskeySuggestBanner() ??
              (setup == null ? _buildSaveLoginsNotice() : null),
        ] else ...[
          ...?_buildBackupWarningBanners() ?? _buildAutofillSuggestBanners(),
        ],
      ],
      if (!picking) ...[
        ...?_buildAutofillListPrefix(),
        ...?_buildListPrefix(),
      ],
    ];
    if (listPrefix.isEmpty && showSuggestions) {
      listPrefix.add(
        DiacMaterialBanner(
          diac: Provider.of<DiacBloc>(context),
        ),
      );
    }

    final kdbxBloc = Provider.of<KdbxBloc>(context);
    final loc = AppLocalizations.of(context);
    final place = _place;
    final isEmptyVault =
        place is AllEntries &&
        _allEntries!.isEmpty &&
        !widget.isAutofillSelector &&
        !picking;
    if (entries.isEmpty) {
      if (_emptyTexts(loc) case final texts when texts.isNotEmpty) {
        listPrefix.add(
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              spacing: 8,
              children: [
                for (final text in texts) ...[
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_editableGroup case final group?
                    when !_isReadOnly &&
                        !_isSearching &&
                        !_isSelecting &&
                        GroupActions.entriesFor(group.file).isNotEmpty) ...[
                  FilledButton.tonal(
                    onPressed: () => GroupActions.of(context).fill(group),
                    child: Text(loc.groupChooseEntries),
                  ),
                ],
              ],
            ),
          ),
        );
      }
    }
    final subgroups = _subgroups;
    final isTrash =
        place is GroupPlace &&
        place.group == place.group.file.recycleBin &&
        !_isReadOnly;
    final navigation = widget.navigation;
    final selecting = _isSelecting;
    final showSections = _showsSections;
    final search = _isSearching ? _searchFor(_filterQuery!) : null;
    final favorites = _favorites();
    final suffix = _buildListSuffix(loc);
    final showAddButton =
        widget.layout == MainLayout.phone &&
        !isEmptyVault &&
        !_isSearching &&
        !selecting &&
        !widget.isAutofillSelector &&
        !picking;

    /// What takes the place of the other buttons of a row.
    Widget? restoreButton(KdbxObject object) => isTrash && !selecting
        ? TextButton(
            onPressed: () => GroupActions.of(context).restore([object]),
            child: Text(loc.restoreFromRecycleBinAction),
          )
        : null;

    return Actions(
      dispatcher: LoggingActionDispatcher(),
      actions: {
        SearchIntent: SearchAction(this),
      },
      child: BackStep(
        enabled: _isSearching && !picking && _isShown,
        onBack: _backFromSearch,
        child: BackStep(
          enabled: selecting && _isShown,
          onBack: () => navigation?.stopSelecting(),
          child: Scaffold(
            bottomNavigationBar: selecting
                ? SelectionBar(navigation: navigation!, shown: _selectable)
                : null,
            appBar: picking
                ? _buildPickerAppBar(context)
                : _buildPlaceAppBar(context),
            body: ProgressOverlay(
              task: task,
              child: isEmptyVault
                  ? NoPasswordsEmptyView(
                      listPrefix: listPrefix,
                      hasSetup: setup?.task == SetupTask.login,
                      onPrimaryButtonPressed: _createEntry,
                    )
                  : AuthPassScrollbar(
                      maybePrimary: true,
                      builder: (context, scrollController) => ListView.builder(
                        controller: _scrollController = scrollController,
                        padding: EdgeInsets.only(
                          // Otherwise the add button covers those of the last
                          // row.
                          bottom:
                              MediaQuery.paddingOf(context).bottom +
                              (showAddButton ? 88 : 0),
                        ),
                        itemCount:
                            1 +
                            subgroups.length +
                            favorites.length +
                            entries.length +
                            suffix.length,
                        itemBuilder: (context, index) {
                          // handle [listPrefix]
                          if (index == 0) {
                            if (listPrefix.isEmpty) {
                              return const SizedBox();
                            }
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: listPrefix,
                            );
                          }
                          index--;
                          if (index < subgroups.length) {
                            final group = subgroups[index];
                            return _SubgroupTile(
                              key: ValueKey(group.uuid.uuid),
                              group: group,
                              dragged: _draggedWith(group),
                              checked: selecting
                                  ? navigation!.selection.contains(group)
                                  : null,
                              action: restoreButton(group),
                              onOpen: () => navigation?.go(GroupPlace(group)),
                              onTap: () {
                                if (!_clickSelects(group)) {
                                  navigation?.go(GroupPlace(group));
                                }
                              },
                              onMenu: _isReadOnly
                                  ? null
                                  : (position) => GroupActions.of(
                                      context,
                                    ).showGroupMenu(group, position),
                            );
                          }
                          index -= subgroups.length;
                          final entryRow = index;
                          final isInFavorites = index < favorites.length;
                          if (!isInFavorites) {
                            index -= favorites.length;
                          }
                          if (!isInFavorites && index >= entries.length) {
                            return suffix[index - entries.length];
                          }

                          final entry = isInFavorites
                              ? favorites[index]
                              : entries[index];

                          final row = PasswordEntryListTileWrapper(
                            key: picking && entry.entry == widget.selectedEntry
                                ? _selectedKey
                                : null,
                            entry: entry,
                            vaultColor: widget.openedKdbxFiles.length > 1
                                ? kdbxBloc
                                      .fileForKdbxFile(entry.entry.file)
                                      .openedFile
                                      .color
                                : null,
                            search: search,
                            selectedEntry: widget.selectedEntry,
                            dragged: _draggedWith(entry.entry),
                            checked: selecting
                                ? navigation!.selection.contains(entry.entry)
                                : null,
                            action: restoreButton(entry.entry),
                            onLongPress: _isReadOnly
                                ? null
                                : () {
                                    _selectionStart = entry.entry;
                                    navigation!.select([entry.entry]);
                                  },
                            canOpenMenu: !_isReadOnly && !selecting,
                            onEntrySelected: (entry, type) {
                              if (_clickSelects(entry)) {
                                return;
                              }
                              _selectedRow = entryRow;
                              _openedBySearch = null;
                              _selectEntry(entry, type);
                            },
                            canCopy: !picking && !selecting,
                            showCopyButtons:
                                !picking &&
                                !selecting &&
                                !widget.isAutofillSelector,
                            showGroup:
                                (_isSearching ||
                                    picking ||
                                    widget.isAutofillSelector) &&
                                (place is! GroupPlace ||
                                    place.group != entry.entry.parent),
                          );
                          if (!showSections ||
                              (index > 0 &&
                                  (isInFavorites ||
                                      entries[index - 1].section ==
                                          entry.section))) {
                            return row;
                          }
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SectionHeading(
                                isInFavorites
                                    ? loc.placeFavorites
                                    : entry.section.isEmpty
                                    ? loc.entriesWithoutTitle
                                    : entry.section,
                              ),
                              row,
                            ],
                          );
                        },
                      ),
                    ),
            ),
            floatingActionButton: showAddButton
                ? FloatingActionButton.extended(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    tooltip: loc.newEntryAction,
                    onPressed: _createEntry,
                    icon: const Icon(AppIcons.add),
                    label: Text(loc.navNew),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Future<void> _createEntry([void Function(KdbxEntry entry)? fillIn]) async {
    final group = _place.target;
    final KdbxFile file;
    if (group != null) {
      file = group.file;
    } else if (widget.kdbxBloc.openedFiles.length == 1) {
      file = widget.openedKdbxFiles.single;
    } else {
      final chosen = await _chooseVault();
      if (chosen == null ||
          !mounted ||
          // It can have been locked meanwhile.
          !widget.kdbxBloc.openedFilesKdbx.contains(chosen)) {
        return;
      }
      file = chosen;
    }
    final entry = widget.kdbxBloc.createEntry(file: file, group: group);
    fillIn?.call(entry);
    await _selectEntry(entry, EntrySelectionType.activeOpen);
  }

  Future<KdbxFile?> _chooseVault() => showDialog<KdbxFile>(
    context: context,
    routeSettings: const RouteSettings(name: '/chooseVault'),
    builder: (context) => SimpleDialog(
      title: Text(AppLocalizations.of(context).newEntryWhere),
      children: [
        for (final vault in widget.kdbxBloc.openedFiles.values) ...[
          SimpleDialogOption(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(vault.kdbxFile),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: VaultMark(vault: vault),
              title: Text(vault.fileSource.displayName),
            ),
          ),
        ],
      ],
    ),
  );

  /// For the shortcut and for the button beside the list.
  void _addEntry([void Function(KdbxEntry entry)? fillIn]) {
    if (widget.isAutofillSelector ||
        widget.picker != null ||
        // On a phone the open entry covers the list.
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    widget.navigation?.showSection(AppSection.entries);
    _createEntry(fillIn);
  }
}

class SearchAction extends Action<SearchIntent> {
  SearchAction(this.state);

  final _PasswordListContentState state;

  @override
  Object? invoke(SearchIntent intent) {
    _logger.info('We should start search.');
    return null;
  }
}

/// Says which letter the entries below it start with.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
      child: Semantics(
        // Screen readers read it by itself, not with the entry below.
        container: true,
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A group in the group which the list shows.
class _SubgroupTile extends StatelessWidget {
  const _SubgroupTile({
    super.key,
    required this.group,
    required this.dragged,
    required this.checked,
    required this.action,
    required this.onOpen,
    required this.onTap,
    required this.onMenu,
  });

  final KdbxGroup group;

  /// What a mouse takes along from here.
  final List<KdbxObject> dragged;

  /// Whether this is selected, or null while nobody selects anything.
  final bool? checked;

  /// Takes the place of the arrow.
  final Widget? action;
  final VoidCallback onOpen;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final checked = this.checked;
    final isChecked = checked == true;
    Widget tile({bool isTarget = false}) => Semantics(
      checked: checked,
      child: Padding(
        // As far from the edge as an entry, so that both look the same when
        // they are selected.
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ListTile(
          contentPadding: EdgeInsetsDirectional.only(
            start: 12,
            end: action == null ? 16 : 0,
          ),
          horizontalTitleGap: 14,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: isTarget
                ? BorderSide(color: colors.primary, width: 2)
                : BorderSide.none,
          ),
          selected: isChecked,
          selectedTileColor: colors.primaryContainer,
          selectedColor: colors.onPrimaryContainer,
          leading: SizedBox(
            width: 40,
            child: isChecked ? const SelectedMark() : GroupIcon(group: group),
          ),
          title: Text(
            groupName(loc, group),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            GroupActions.contentsOf(loc, group) ?? loc.contentsNone,
          ),
          trailing: checked == null
              ? action == null
                    ? const Icon(AppIcons.chevronRight)
                    : NotDraggable(child: action!)
              // Everything else of the row selects it.
              : NotDraggable(
                  child: IconButton(
                    icon: const Icon(AppIcons.chevronRight),
                    tooltip: loc.groupGoTo(groupName(loc, group)),
                    onPressed: onOpen,
                  ),
                ),
          onTap: onTap,
        ),
      ),
    );
    return LongPressMenu(
      onMenu: onMenu,
      child: onMenu == null
          ? tile()
          : TreeDraggable(
              objects: dragged,
              onTap: onTap,
              child: TreeDropTarget(
                group: group,
                builder: (context, isTarget) => tile(isTarget: isTarget),
              ),
            ),
    );
  }
}

/// Takes the place of the picture of what is selected.
class SelectedMark extends StatelessWidget {
  const SelectedMark({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
      child: Icon(AppIcons.check, color: colors.onPrimary),
    );
  }
}

class PasswordEntryListTileWrapper extends StatelessWidget {
  const PasswordEntryListTileWrapper({
    super.key,
    required this.entry,
    required this.selectedEntry,
    this.vaultColor,
    required this.search,
    required this.onEntrySelected,
    this.canCopy = true,
    this.showCopyButtons = true,
    this.showGroup = true,
    this.dragged = const [],
    this.checked,
    this.action,
    this.onLongPress,
    this.canOpenMenu = false,
  });

  final EntryViewModel entry;
  final KdbxEntry? selectedEntry;

  /// The color of its vault, where there are entries of several.
  final Color? vaultColor;
  final EntrySearch? search;
  final OnEntrySelected onEntrySelected;

  /// Whether swiping copies the password or username.
  final bool canCopy;

  final bool showCopyButtons;

  /// Whether the row says in which group the entry is.
  final bool showGroup;

  /// What a mouse takes along from this row.
  final List<KdbxObject> dragged;

  /// Whether this is selected, or null while nobody selects anything.
  final bool? checked;

  /// Takes the place of the buttons to copy.
  final Widget? action;

  /// For a finger. The mouse has a menu instead.
  final VoidCallback? onLongPress;
  final bool canOpenMenu;

  Future<void> _showMenu(BuildContext context, Offset position) {
    final loc = AppLocalizations.of(context);
    final commonFields = context.read<CommonFields>();
    return GroupActions.of(context).showEntryMenu(
      entry.entry,
      position,
      before: [
        if (!entry.entry
            .getString(commonFields.password.key)
            .isNullOrEmpty()) ...[
          MenuAction(
            icon: AppIcons.copy,
            title: loc.swipeCopyPassword,
            keys: AuthPassShortcut.keysFor<CopyPasswordIntent>(context),
            onSelected: () {
              if (context.mounted) {
                _copyPassword(
                  context,
                  commonFields,
                  loc,
                  analyticsAction: 'menu',
                );
              }
            },
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final commonFields = Provider.of<CommonFields>(context);
    void onTap() => onEntrySelected(entry.entry, EntrySelectionType.activeOpen);
    Widget row([ShowSwipe? showSwipe]) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      // Inside the swipe, which would take the mouse otherwise.
      child: TreeDraggable(
        objects: dragged,
        onTap: onTap,
        child: PasswordEntryTile(
          vm: entry,
          isSelected: checked ?? entry.entry == selectedEntry,
          checked: checked,
          vaultColor: vaultColor,
          search: search,
          showGroup: showGroup,
          semanticsActions: canCopy
              ? {
                  CustomSemanticsAction(label: loc.swipeCopyPassword): () =>
                      _copyPassword(
                        context,
                        commonFields,
                        loc,
                        analyticsAction: 'semantic',
                      ),
                  CustomSemanticsAction(label: loc.swipeCopyUsername): () =>
                      _copyUsername(
                        context,
                        commonFields,
                        loc,
                        analyticsAction: 'semantic',
                      ),
                }
              : null,
          onTap: onTap,
          trailing: action != null
              ? (_) => [action!]
              : showCopyButtons
              ? (hovered) => _copyButtons(
                  context,
                  hovered: hovered,
                  showSwipe: showSwipe,
                )
              : null,
        ),
      ),
    );
    return LongPressMenu(
      onLongPress: onLongPress,
      onMenu: canOpenMenu
          ? (position) => _showMenu(context, position)
          : onLongPress == null
          ? null
          : (_) => onLongPress!(),
      child: canCopy
          ? SwipeToCopy(
              key: ValueKey(entry.entry.uuid),
              onCopy: (direction) => direction == SwipeToCopy.username
                  ? _copyUsername(context, commonFields, loc)
                  : _copyPassword(context, commonFields, loc),
              builder: (context, showSwipe) => row(showSwipe),
            )
          : row(),
    );
  }

  /// One menu for all values, or a button for each while the mouse is over the
  /// row.
  ///
  /// The menu is there to teach the swipe, so it plays it with [showSwipe].
  List<Widget> _copyButtons(
    BuildContext context, {
    required bool hovered,
    required ShowSwipe? showSwipe,
  }) {
    final loc = AppLocalizations.of(context);
    final commonFields = Provider.of<CommonFields>(context);
    final getString = entry.entry.getString;
    final hasUsername = !getString(commonFields.userName.key).isNullOrEmpty();
    final hasPassword = !getString(commonFields.password.key).isNullOrEmpty();
    final codeKey = KdbxTotp.preferredField(getString);
    if (!hovered) {
      return [
        if (hasUsername || hasPassword || codeKey != null) ...[
          _CopyMenu(
            copyUsername: hasUsername
                ? () {
                    showSwipe?.call(SwipeToCopy.username);
                    _copyUsername(
                      context,
                      commonFields,
                      loc,
                      analyticsAction: 'menu',
                    );
                  }
                : null,
            copyPassword: hasPassword
                ? () {
                    showSwipe?.call(SwipeToCopy.password);
                    _copyPassword(
                      context,
                      commonFields,
                      loc,
                      analyticsAction: 'menu',
                    );
                  }
                : null,
            copyCode: codeKey != null
                ? () => _copyCode(context, codeKey)
                : null,
          ),
        ],
      ];
    }
    return [
      if (hasUsername) ...[
        IconButton(
          icon: const Icon(AppIcons.user),
          tooltip: loc.swipeCopyUsername,
          onPressed: () => _copyUsername(
            context,
            commonFields,
            loc,
            analyticsAction: 'button',
          ),
        ),
      ],
      if (codeKey != null) ...[
        IconButton(
          icon: const Icon(AppIcons.timer),
          tooltip: loc.entryCopyValue(loc.entryCode),
          onPressed: () => _copyCode(context, codeKey),
        ),
      ],
      if (hasPassword) ...[
        IconButton(
          icon: const Icon(AppIcons.copy),
          tooltip: loc.swipeCopyPassword,
          onPressed: () => _copyPassword(
            context,
            commonFields,
            loc,
            analyticsAction: 'button',
          ),
        ),
      ],
    ];
  }

  Future<void> _copyCode(BuildContext context, KdbxKey key) async {
    final loc = AppLocalizations.of(context);
    final code = EntryCode.read(entry.entry.getString, key);
    final totp = code.totp;
    if (totp == null) {
      context.showSnackBar(code.errorText(loc));
      return;
    }
    await copySecret(totp.code);
    if (context.mounted) {
      context.showSnackBar(loc.doneCopiedCode);
    }
  }

  Future<void> _copyUsername(
    BuildContext context,
    CommonFields commonFields,
    AppLocalizations loc, {
    @NonNls String analyticsAction = 'swipe',
  }) async {
    final analytics = context.read<Analytics>();
    final stringValue = entry.entry.getString(commonFields.userName.key);
    if (stringValue == null || stringValue.isNullOrEmpty()) {
      context.showSnackBar(loc.copyUsernameNotExists);
      return;
    }
    await copyText(
      stringValue.getText() ?? CharConstants.empty,
      isSecret: commonFields.isSecret(commonFields.userName.key, stringValue),
    );
    // ignore: use_build_context_synchronously
    context.showSnackBar(loc.doneCopiedUsername);
    analytics.events.trackCopyUsername(action: analyticsAction);
  }

  Future<void> _copyPassword(
    BuildContext context,
    CommonFields commonFields,
    AppLocalizations loc, {
    @NonNls String analyticsAction = 'swipe',
  }) async {
    final stringValue = entry.entry.getString(commonFields.password.key);
    if (stringValue == null || stringValue.isNullOrEmpty()) {
      context.showSnackBar(loc.copyPasswordNotExists);
      return;
    }
    await copySecret(stringValue.getText() ?? CharConstants.empty);
    // ignore: use_build_context_synchronously
    context.showSnackBar(loc.doneCopiedPassword);
    // ignore: use_build_context_synchronously
    context.read<Analytics>().events.trackCopyPassword(action: analyticsAction);
  }
}

/// Copies a value of an entry, and teaches the swipe which does the same.
///
/// Swiping is the quick way, but nobody finds it without being told.
class _CopyMenu extends StatelessWidget {
  const _CopyMenu({
    required this.copyUsername,
    required this.copyPassword,
    required this.copyCode,
  });

  /// Null if the entry has none. The same goes for the others.
  final VoidCallback? copyUsername;
  final VoidCallback? copyPassword;
  final VoidCallback? copyCode;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final canSwipe = SwipeToCopy.isUsual(context);
    return PopupMenuButton<VoidCallback>(
      icon: const Icon(AppIcons.copy),
      tooltip: loc.entryCopyAction,
      onSelected: (copy) => copy(),
      itemBuilder: (context) => [
        if (copyUsername case final copy?) ...[
          PopupMenuItem(
            value: copy,
            child: _CopyMenuRow(
              icon: AppIcons.user,
              label: loc.swipeCopyUsername,
              swipeRight: canSwipe ? !ltr : null,
            ),
          ),
        ],
        if (copyPassword case final copy?) ...[
          PopupMenuItem(
            value: copy,
            child: _CopyMenuRow(
              icon: AppIcons.key,
              label: loc.swipeCopyPassword,
              swipeRight: canSwipe ? ltr : null,
            ),
          ),
        ],
        if (copyCode case final copy?) ...[
          PopupMenuItem(
            value: copy,
            child: _CopyMenuRow(
              icon: AppIcons.timer,
              label: loc.entryCopyValue(loc.entryCode),
            ),
          ),
        ],
      ],
    );
  }
}

class _CopyMenuRow extends StatelessWidget {
  const _CopyMenuRow({
    required this.icon,
    required this.label,
    this.swipeRight,
  });

  final IconData icon;
  final String label;

  /// The direction of the swipe which does the same, null if there is none.
  final bool? swipeRight;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final swipeRight = this.swipeRight;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      subtitle: swipeRight == null
          ? null
          // Screen readers use swipes for themselves, and offer the same
          // actions for the row.
          : ExcludeSemantics(
              child: Text.rich(
                TextSpan(
                  children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Icon(
                        swipeRight ? AppIcons.swipeRight : AppIcons.swipeLeft,
                        size: 18,
                        color: colors.primary,
                      ),
                    ),
                    const TextSpan(text: CharConstants.space),
                    TextSpan(
                      text: swipeRight
                          ? loc.copyMenuSwipeRight
                          : loc.copyMenuSwipeLeft,
                    ),
                  ],
                ),
                style: TextStyle(color: colors.primary),
              ),
            ),
    );
  }
}

class NoPasswordsEmptyView extends StatelessWidget {
  const NoPasswordsEmptyView({
    super.key,
    this.onPrimaryButtonPressed,
    this.listPrefix,
    this.hasSetup = false,
  });

  final List<Widget>? listPrefix;
  final VoidCallback? onPrimaryButtonPressed;

  /// Whether a [SetupCard] has the button already.
  final bool hasSetup;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return CustomScrollView(
      slivers: <Widget>[
        SliverList.list(children: listPrefix ?? const []),
        if (hasSetup) ...[
          SliverPadding(
            // In line with the entries which will be there.
            padding: const EdgeInsets.all(20),
            sliver: SliverToBoxAdapter(
              child: Text(
                loc.emptyVaultLogins,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ] else ...[
          // Scrolls if there is not enough room, for example with large text.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Align(
                alignment: const Alignment(0, -0.7),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text(
                      '🤗️', // NON-NLS
                      style: TextStyle(fontSize: 64),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      loc.emptyPasswordVaultPlaceholder,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    PrimaryButton(
                      onPressed: onPrimaryButtonPressed,
                      child: Text(loc.emptyPasswordVaultButtonLabel),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class UnsupportedWrite extends StatelessWidget {
  const UnsupportedWrite({super.key, required this.source});

  final FileSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Card(
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: <Widget>[
              Icon(AppIcons.warning, color: theme.colorScheme.error),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    Text(loc.changesWithoutSaving(source.displayName)),
                    const SizedBox(height: 4),
                    Text(source.displayPath, style: theme.textTheme.bodySmall),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        //                        FlatButton(
                        //                          child: const Text('Dismiss'),
                        //                          onPressed: () {},
                        //                        ),
                        TextButton(
                          onPressed: () async {
                            final bloc = Provider.of<KdbxBloc>(
                              context,
                              listen: false,
                            );
                            await bloc.saveLocally(source);
                          },
                          child: Text(loc.changesSaveLocally),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PasswordEntryTile extends StatefulWidget {
  const PasswordEntryTile({
    super.key,
    required this.vm,
    required this.isSelected,
    required this.search,
    this.showGroup = true,
    this.vaultColor,
    this.semanticsActions,
    this.onTap,
    this.trailing,
    this.checked,
  });

  final EntryViewModel vm;
  final bool isSelected;

  /// Whether this is selected together with others, or null while nobody
  /// selects anything.
  final bool? checked;

  /// What the row marks and explains, if it is a result.
  final EntrySearch? search;
  final bool showGroup;

  /// The color of its vault, where there are entries of several.
  final Color? vaultColor;

  /// What a screen reader offers for the row.
  final Map<CustomSemanticsAction, VoidCallback>? semanticsActions;
  final VoidCallback? onTap;

  /// The buttons of the row, which can depend on whether the mouse is over it.
  final List<Widget> Function(bool hovered)? trailing;

  @override
  State<PasswordEntryTile> createState() => _PasswordEntryTileState();
}

class _PasswordEntryTileState extends State<PasswordEntryTile> {
  bool _hovered = false;

  EntryViewModel get vm => widget.vm;
  bool get isSelected => widget.isSelected;

  @override
  Widget build(BuildContext context) {
    final commonFields = Provider.of<CommonFields>(context);
    final username = vm.entry.getString(commonFields.userName.key);
    final displayUsername = username.isNullOrEmpty()
        ? null
        : username is ProtectedValue
        ? nonNls('*') * 10
        : username?.getText();
    final theme = Theme.of(context);
    final fgColor = isSelected ? theme.colorScheme.onPrimaryContainer : null;
    final secondaryColor = fgColor ?? theme.colorScheme.onSurfaceVariant;
    final loc = AppLocalizations.of(context);
    const shape = BorderRadius.all(Radius.circular(12));

    final row = InkWell(
      onTap: widget.onTap,
      onHover: (hovered) => setState(() => _hovered = hovered),
      borderRadius: shape,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 12,
            child: widget.vaultColor == null
                ? null
                : Center(
                    heightFactor: 1,
                    child: Container(
                      width: 4,
                      height: 28,
                      decoration: BoxDecoration(
                        color: widget.vaultColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
          ),
          if (widget.checked == true) ...[
            const SelectedMark(),
          ] else ...[
            EntryAvatar(vm: vm, isSelected: isSelected),
          ],
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DefaultTextStyle(
                    style: theme.textTheme.titleMedium!.copyWith(
                      fontWeight: FontWeight.w600,
                      color: fgColor,
                    ),
                    child: Text.rich(
                      _highlightMatches(
                            // Only spaces are no title either.
                            vm.section.isEmpty ? null : vm.label,
                            theme.colorScheme,
                          ) ??
                          TextSpan(text: loc.noTitle),
                      //                      style: theme.textTheme.subtitle1.copyWith(fontWeight: null),
                    ),
                  ),
                  const SizedBox(height: 2),
                  DefaultTextStyle(
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontSize: 13,
                      color: secondaryColor,
                    ),
                    child: Text.rich(
                      _highlightMatches(
                            displayUsername,
                            theme.colorScheme,
                          ) ??
                          TextSpan(text: loc.noUsername),
                      style: theme.textTheme.bodyLarge!.copyWith(
                        fontSize: 12,
                        color: secondaryColor,
                        fontFeatures: AuthPassTheme.exactCharacters,
                      ),
                    ),
                  ),
                  if (_thirdLine(commonFields)
                      case (
                            final icon,
                            final text,
                          )?) ...[
                    Row(
                      children: [
                        Icon(icon, size: 12, color: secondaryColor),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text.rich(
                            text,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            maxLines: 1,
                            style: theme.textTheme.bodySmall!.copyWith(
                              fontSize: 10,
                              color: secondaryColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (widget.trailing?.call(_hovered) case final buttons?) ...[
            for (final button in buttons) ...[
              NotDraggable(child: button),
            ],
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      selected: isSelected,
      checked: widget.checked,
      customSemanticsActions: widget.semanticsActions,
      child: Material(
        color: isSelected
            ? theme.colorScheme.primaryContainer
            : Colors.transparent,
        borderRadius: shape,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            // Fingers need more room than a mouse.
            minHeight: SwipeToCopy.isUsual(context) ? 68 : 58,
          ),
          child: row,
        ),
      ),
    );
  }

  /// Why this is a result, if that is not visible yet, or the group.
  (IconData, InlineSpan)? _thirdLine(CommonFields commonFields) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final search = widget.search;
    if (search?.reason(vm) case final key?) {
      final value = vm.entry.getString(key);
      return key == KdbxKeyCommon.URL && value is PlainValue
          ? (
              AppIcons.link,
              _highlightMatches(
                _matchingLine(
                  search!,
                  EntrySearch.withoutScheme(value.getText()!.trim()),
                ),
                colors,
              )!,
            )
          : (
              AppIcons.search,
              TextSpan(
                text: loc.searchFoundIn(
                  commonFields[key]?.displayName ?? key.key,
                ),
              ),
            );
    }
    return widget.showGroup && vm.groupNames.length > 1
        ? (
            AppIcons.folder,
            _highlightMatches(
              vm.groupNames.sublist(1).join(CharConstants.chevronRight),
              colors,
            )!,
          )
        : null;
  }

  /// An entry can have several websites, one per line.
  static String _matchingLine(EntrySearch search, String text) =>
      LineSplitter.split(text).firstWhere(
        (line) => search.matchesIn(line).isNotEmpty,
        orElse: () => text,
      );

  InlineSpan? _highlightMatches(String? text, ColorScheme colors) {
    if (text == null) {
      return null;
    }
    var end = 0;
    final spans = <TextSpan>[];
    for (final (from, to)
        in widget.search?.matchesIn(text) ?? const <(int, int)>[]) {
      spans
        ..add(TextSpan(text: text.substring(end, from)))
        ..add(
          TextSpan(
            text: text.substring(from, to),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colors.onSearchMatch,
              backgroundColor: colors.searchMatch,
            ),
          ),
        );
      end = to;
    }
    return TextSpan(
      children: [
        ...spans,
        TextSpan(text: text.substring(end)),
      ],
    );
  }
}

class EntryIcon extends StatelessWidget {
  const EntryIcon({
    super.key,
    required this.vm,
    required this.fallback,
    required this.size,
    this.frame,
  });

  final EntryViewModel vm;
  final double size;

  /// Puts something around the icon of the website.
  final Widget Function(Widget image)? frame;
  final Widget Function(BuildContext context) fallback;

  @override
  Widget build(BuildContext context) {
    final env = context.watch<Env>();
    final appData = context.watch<AppData>();
    if (!(appData.fetchWebsiteIcons ??
        env.featureFetchWebsiteIconEnabledByDefault)) {
      return fallback(context);
    }

    final url = vm.website;
    if (url == null) {
      return fallback(context);
    }

    final authPassCloudBloc = context.watch<AuthPassCloudBloc>();

    return CachedNetworkImage(
      cacheManager: context.watch<AuthPassCacheManager>(),
      width: size,
      height: size,
      imageUrl: authPassCloudBloc.imageBaseUrl
          .replace(queryParameters: <String, String>{nonNls('url'): url})
          .toString(),
      imageBuilder: frame == null
          ? null
          : (context, image) => frame!(Image(image: image)),
      errorWidget: (context, _, dynamic _) {
        return fallback(context);
      },
    );
  }

  static Widget defaultIcon(
    EntryViewModel vm,
    Color? fgColor,
    ThemeData theme,
    double size,
  ) => defaultIconForEntry(
    vm.entry,
    fgColor,
    theme,
    size,
  );

  static Widget defaultIconForEntry(
    KdbxEntry entry,
    Color? fgColor,
    ThemeData theme,
    double size,
  ) {
    return entry.customIcon?.let(
          (customIcon) => Image.memory(
            customIcon.data,
            width: size,
            height: size,
            fit: BoxFit.contain,
          ),
        ) ??
        PredefinedIcons.iconFor(entry.icon.get()!).widget(
          color: fgColor ?? theme.colorScheme.onSurfaceVariant,
          size: size,
        );
  }
}
