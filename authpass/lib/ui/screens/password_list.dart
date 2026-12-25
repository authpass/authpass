import 'dart:async';
import 'dart:collection';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_mailbox.dart';
import 'package:authpass/ui/screens/entry_code.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/group_list.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/password_list_drawer.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/ui/widgets/backup_warning_banner.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/ui/widgets/savefile/save_changed_files.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/cache_manager.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:badges/badges.dart' as badges;
import 'package:built_collection/built_collection.dart';
import 'package:cached_network_image/cached_network_image.dart';
// import 'package:collection/collection.dart' show IterableExtension;
import 'package:diac_client/diac_client.dart';
import 'package:flinq/flinq.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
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
      _labelComparable = entry.label?.toLowerCase() ?? CharConstants.empty,
      groupNames = _createGroupNames(entry.parent),
      fileColor = kdbxBloc.fileForKdbxFile(entry.file).openedFile.color;

  static const websiteKey = KdbxKeyCommon.URL;

  final KdbxBloc kdbxBloc;
  final KdbxEntry entry;

  late final String? website = _normalizeUrl();

  /// Read on demand, because only the entry details show it.
  late final EntryPasskey? passkey = EntryPasskey.of(entry);
  final String? label;
  final String _labelComparable;
  final List<String> groupNames;
  final Color? fileColor;

  static final hasSchemaRegexp = RegExp(r'^https?://');
  static final hasNewline = RegExp('[\r\n]');

  // Reload can detach an entry while its editor is opening.
  static List<String> _createGroupNames(KdbxGroup? group) =>
      group?.breadcrumbs.map((e) => e.name.get()!).toList() ?? const [];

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
    try {
      // If the url contains newlines, just take the first line.
      var urlToParse = url.split(hasNewline).first;
      if (!url.startsWith(hasSchemaRegexp)) {
        urlToParse = 'http://$urlToParse'; // NON-NLS
      }
      final parsed = Uri.parse(urlToParse);
      final resolved = parsed.resolve('/'); // NON-NLS
      //      _logger
      //          .finer('url $url ($parsed) with scheme $ret resolved to $resolved');
      return resolved.toString();
    } catch (e) {
      return null;
    }
  }

  @override
  int compareTo(EntryViewModel other) {
    if (entry == other.entry) {
      return 0;
    }
    return _labelComparable
        .compareTo(other._labelComparable)
        .unlessZero(() => entry.uuid.uuid.compareTo(other.entry.uuid.uuid));
  }
}

extension on int {
  int unlessZero(int Function() cb) => this == 0 ? cb() : this;
}

typedef OnEntrySelected =
    void Function(KdbxEntry entry, EntrySelectionType type);

class PasswordList extends StatelessWidget {
  const PasswordList({
    super.key,
    required this.onEntrySelected,
    this.selectedEntry,
  });

  static const routeSettings = RouteSettings(name: '/passwordList');

  static Route<void> route({
    required void Function(BuildContext context, KdbxEntry entry) onOpen,
  }) => MaterialPageRoute(
    settings: routeSettings,
    builder: (context) => PasswordList(
      onEntrySelected: (entry, type) {
        if (type == EntrySelectionType.activeOpen) {
          onOpen(context, entry);
        }
      },
    ),
  );

  final KdbxEntry? selectedEntry;
  final OnEntrySelected onEntrySelected;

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

  @override
  _PasswordListContentState createState() => _PasswordListContentState();
}

class PasswordListFilterIsolateRunner {
  static List<EntryViewModel> filterEntries(
    AppData appData,
    List<EntryViewModel> allEntries,
    String query, {
    int maxResults = 30,
  }) {
    final searchKeys = appData.searchFields == CharConstants.star
        ? null
        : (appData.searchFields
                  ?.split(CharConstants.comma)
                  .map((e) => KdbxKey(e))
                  .toSet() ??
              searchFields);
    final terms = query.toLowerCase().split(CharConstants.space);
    return allEntries
        .where((entry) => matches(searchKeys, entry, terms))
        // take no more than 30 for now.
        .take(maxResults)
        .toList(growable: false);
  }

  static final searchFields = CommonFields.defaultSearchFields;

  static bool matches(
    Set<KdbxKey>? searchFields,
    EntryViewModel entry,
    List<String> filterTerms,
  ) {
    for (final term in filterTerms) {
      final matchesNoGroupName = entry.groupNames
          .where((string) => string.toLowerCase().contains(term))
          .isEmpty;
      if (searchFields == null) {
        if (entry.entry.stringEntries
                .where(
                  (element) =>
                      element.value?.getText()?.toLowerCase().contains(term) ==
                      true,
                )
                .isEmpty &&
            matchesNoGroupName) {
          return false;
        }
        continue;
      }
      if (searchFields
              .where(
                (field) =>
                    entry.entry
                        .getString(field)
                        ?.getText()
                        ?.toLowerCase()
                        .contains(term) ==
                    true,
              )
              .isEmpty &&
          matchesNoGroupName) {
        return false;
      }
    }
    return true;
  }
}

class GroupFilterEntry {
  const GroupFilterEntry({required this.group, required this.isRecursive});

  final KdbxGroup group;
  final bool isRecursive;
}

class GroupFilter {
  const GroupFilter({
    this.groups = const [],
    required this.showRecycleBin,
    required this.showActive,
    required String name,
  }) : _name = name,
       nameLoc = null;

  const GroupFilter._({
    required this.showRecycleBin,
    required this.showActive,
    required this.nameLoc,
  }) : groups = const [],
       _name = null;

  static final defaultGroupFilter = GroupFilter._(
    showRecycleBin: false,
    showActive: true,
    nameLoc: (loc) => loc.passwordFilterHideDeleted,
  );
  static final recycleBin = GroupFilter._(
    showRecycleBin: true,
    showActive: false,
    nameLoc: (loc) => loc.passwordFilterOnlyDeleted,
  );

  final List<GroupFilterEntry> groups;

  /// show items which are in the recycle bins.
  final bool showRecycleBin;

  /// show items which are not in recycle bins.
  final bool showActive;

  /// Name to display.
  final String? _name;

  final String Function(AppLocalizations loc)? nameLoc;

  String name(AppLocalizations loc) {
    return _name ?? nameLoc!(loc);
  }

  Iterable<KdbxEntry> getEntries(List<KdbxFile> files) {
    if (groups.isNotEmpty) {
      return groups.expand((groupSelected) {
        final groups = groupSelected.isRecursive
            ? groupSelected.group.getAllGroups()
            : [groupSelected.group];
        if (showRecycleBin && showActive) {
          return groups.expand((g) => g.entries);
        } else if (showActive) {
          return groups
              .where((g) => g == groupSelected.group || g.file.recycleBin != g)
              .expand((g) => g.entries);
        } else if (showRecycleBin) {
          return groups
              .where((g) => g.file.recycleBin == g)
              .expand((g) => g.entries);
        } else {
          throw StateError(
            'Impossible. (showRecycleBin: $showRecycleBin,'
            'showActive: $showActive)',
          );
        }
      });
    }
    return files.expand((f) {
      if (showRecycleBin && showActive) {
        return f.body.rootGroup.getAllEntries();
      } else {
        final recycleBin = f.recycleBin;
        if (showRecycleBin) {
          return recycleBin?.entries ?? [];
        } else {
          return f.body.rootGroup
              .getAllGroups()
              .where((g) => g != recycleBin)
              .expand((e) => e.entries);
        }
      }
    });
  }
}

class _CancelSearchFilterAction extends Action<CancelSearchFilterIntent> {
  _CancelSearchFilterAction(this.state);

  final _PasswordListContentState state;

  @override
  bool isActionEnabled = false;

  void updateEnabled() {
    final isEnabled = state._filterQuery != null;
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
    state._cancelFilter();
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

  /// Asks [_AddEntryMenu] to open.
  final _addMenuRequests = _AddMenuRequests();
  final ValueNotifier<GroupFilter> _groupFilterNotifier = ValueNotifier(
    GroupFilter.defaultGroupFilter,
  );

  IntentActionRegistration? _actionsRegistration;

  late final _CancelSearchFilterAction cancelSearchFilterAction =
      _CancelSearchFilterAction(this);

  GroupFilter get _groupFilter => _groupFilterNotifier.value;

  //  List<EntryViewModel> get _allEntries => _groupFilter == null
  //      ? widget.entries
  //      : _groupFilter
  //          .getAllEntries()
  //          .map((e) => EntryViewModel(e, widget.kdbxBloc))
  //          .toList();
  List<EntryViewModel>? _allEntries;

  AndroidAutofillRequest? _autofillRequest;

  bool get _isPopupPicker =>
      widget.isAutofillSelector &&
      (AndroidPopupSession.isPicker ||
          _autofillRequest?.popupNeedsUsername != null);

  Future<void> _selectEntry(KdbxEntry entry, EntrySelectionType type) async {
    if (entry.isRemovedByMerge) {
      return;
    }
    if (widget.picker != null) {
      widget._onEntrySelected(entry, type);
      return;
    }
    final analytics = context.read<Analytics>();
    final events = analytics.events;
    if (widget.isAutofillSelector && type == EntrySelectionType.activeOpen) {
      final request = _autofillRequest;
      if (request != null &&
          await request.fill(
            context,
            entry,
            context.read<CommonFields>(),
            analytics.trackAutofillOutcome,
          )) {
        events.trackAutofillSelect();
      }
      return;
    }
    widget._onEntrySelected(entry, type);
    events.trackSelectEntry(type: type);
  }

  //  final _isolateRunner = IsolateRunner.spawn();

  AutofillServiceStatus? _autofillStatus;

  /// iOS's answer to the same question [_autofillStatus] asks on android.
  /// Null until asked, and on every other platform.
  bool? _iosAutofillEnabled;
  bool? _dismissedAutofillSuggestion;

  @override
  void initState() {
    super.initState();
    _logger.finer('Initializing password list content.');
    //    _isolateRunner.then((runner) => runner.run(PasswordListFilterIsolateRunner.init, widget.entries)).then((result) {
    //      _logger.finer('Initializd filter isolate $result');
    //    });
    WidgetsBinding.instance.addObserver(this);
    _updateAllEntries();
    _groupFilterNotifier.addListener(_updateAllEntries);
    _updateAutofillPrefs();
    _updateAutofillMetadata();
    _updateDismissedBanners(widget.appData);
    if (widget.picker != null) {
      _cancelFilter();
    }
  }

  void _updateDismissedBanners(AppData data) {
    _dismissedLocalFilesReady = true;
    setState(() {
      _dismissedLocalFiles = data.dismissedBackupLocalFiles;
      _dismissedAutofillSuggestion = data.dismissedAutofillSuggestion;
    });
  }

  Future<void> _updateAutofillPrefs() async {
    if (AuthPassPlatform.isWeb) {
      return;
    }
    if (AuthPassPlatform.isIOS) {
      // The autofill_service plugin has no iOS implementation — its method
      // channel answers every call with a version string — so asking it here
      // would only throw. iOS keeps the answer in the credential identity
      // store instead.
      _iosAutofillEnabled = await context
          .read<KdbxBloc>()
          .autofillIdentities
          .isEnabled();
      _logger.fine(
        'autofill credential provider enabled: $_iosAutofillEnabled',
      );
    } else {
      _autofillStatus = await AutofillService().status();
    }
    if (!mounted) {
      return;
    }
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      context.read<Analytics>().trackAutofillState(
        AuthPassPlatform.isIOS
            ? _iosAutofillEnabled
            : switch (_autofillStatus) {
                AutofillServiceStatus.enabled => true,
                AutofillServiceStatus.disabled => false,
                _ => null,
              },
      );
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
  }

  /// Whether the list currently shows url matches rather than a text search.
  bool _autofillMatchedByUrl = false;

  void _updateAllEntries() {
    final watch = Stopwatch()..start();
    var entries = _groupFilter.getEntries(widget.openedKdbxFiles);
    if (widget.picker case final picker?) {
      entries = entries.where(picker.entries.contains);
    }
    if (widget.isAutofillSelector) {
      final username = _autofillRequest?.popupNeedsUsername;
      final files = AndroidAutofillRequest.eligibleVaults(
        widget.kdbxBloc,
      ).toSet();
      // A selected group supplies its own entries regardless of the file list.
      entries = entries.where(
        (entry) =>
            files.contains(entry.file) &&
            (!_isPopupPicker ||
                (username != null &&
                    AndroidAutofillRequest.canSuggest(
                      entry,
                      username: username,
                    ))),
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
    //    final allEntries = _groupFilter
    //        .getEntries(widget.openedKdbxFiles)
    //        .map((e) => EntryViewModel(e, widget.kdbxBloc))
    //        .toSet()
    //        .toList(growable: false);
    //    allEntries
    //        .sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    _allEntries = allEntries.toList(growable: false);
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
          : PasswordListFilterIsolateRunner.filterEntries(
              widget.appData,
              _allEntries!,
              query,
            );
    }
    watch.stop();
    _logger.finer(
      'Rebuilding PasswordList. (${_allEntries!.length} entries)'
      ' ${watch.elapsedMilliseconds}ms',
    );
    setState(() {});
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
    if (oldWidget.openedKdbxFiles != widget.openedKdbxFiles) {
      final selected = _groupFilter.groups;
      final live = selected
          .map((item) => item.group)
          .where(
            (group) =>
                !group.isRemovedByMerge &&
                widget.openedKdbxFiles.contains(group.file),
          )
          .toSet();
      if (live.length != selected.length) {
        // The notifier rebuilds the list, retaining the current query.
        _groupFilterNotifier.value = _filterForGroups(
          AppLocalizations.of(context),
          live,
        );
        return;
      }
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
        onInvoke: (intent) => setState(() {
          if (_filterQuery == null || _filteredEntries == null) {
            _filterQuery ??= CharConstants.empty;
            _filteredEntries = _allEntries;
          }
          _selectAllFilter();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _filterFocusNode.requestFocus();
          });
        }),
      ),
      NewEntryIntent: CallbackAction(onInvoke: (intent) => _addEntry()),
      MoveUpIntent: CallbackAction(onInvoke: (intent) => _selectNextEntry(-1)),
      MoveDownIntent: CallbackAction(onInvoke: (intent) => _selectNextEntry(1)),
      // CancelSearchFilterIntent:
      //     CallbackAction(onInvoke: (intent) => _cancelFilter()),
      CancelSearchFilterIntent: cancelSearchFilterAction,
    });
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

  void _selectNextEntry(int next) {
    final entries = _filteredEntries ?? _allEntries!;
    if (entries.isEmpty) {
      return;
    }
    final idx = entries.indexWhere((a) => a.entry == widget.selectedEntry);
    // right now we ignore the fact that the user might select a list item which is not in view.
    // https://github.com/flutter/flutter/issues/12319
    if (idx < 0) {
      _selectEntry(entries.first.entry, EntrySelectionType.passiveHighlight);
    } else if (widget.picker != null) {
      _selectEntry(
        entries[(idx + next).clamp(0, entries.length - 1)].entry,
        EntrySelectionType.passiveHighlight,
      );
    } else {
      // new Index, modulo entry length to make sure we wrap around the end..
      final newIndex = (idx + next) % entries.length;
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
    if (widget.picker == null) {
      _filterFocusNode.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    _groupFilterNotifier.removeListener(_updateAllEntries);
    _groupFilterNotifier.dispose();
    _addMenuRequests.dispose();
    _actionsRegistration?.dispose();
    super.dispose();
  }

  AppBar _buildDefaultAppBar(BuildContext context) {
    final kdbxBloc = Provider.of<KdbxBloc>(context);
    final isDirty = kdbxBloc.openedFiles.entries.any(
      (element) =>
          element.key.supportsWrite && element.value.kdbxFile.hasChangesToSave,
    );
    final loc = AppLocalizations.of(context);
    return AppBar(
      title: const Text('AuthPass'), // NON-NLS
      actions: <Widget>[
        ...?!isDirty
            ? null
            : [
                Builder(
                  builder: (context) => IconButton(
                    icon: Icon(
                      AppIcons.save,
                      semanticLabel: loc.saveButtonLabel,
                    ),
                    onPressed: () => saveChangedFiles(context),
                  ),
                ),
              ],
        //        IconButton(
        //          icon: Icon(FontAwesomeIcons.sitemap),
        //          onPressed: () async {
        //            final groupFilter =
        //                await Navigator.of(context).push(GroupList.route(null));
        //            setState(() {
        //              _groupFilter = groupFilter;
        //              _filteredEntries = null;
        //              _filterTextEditingController.text = '';
        //            });
        //          },
        //        ),
        PopupMenuButton<VoidCallback>(
          icon: const Icon(AppIcons.filter),
          tooltip: loc.filterButtonLabel,
          onSelected: (value) async {
            value();
            _logger.fine('onchanged - $value');
          },
          itemBuilder: (context) {
            final availableFilter = [
              GroupFilter.defaultGroupFilter,
              GroupFilter.recycleBin,
            ];
            if (!availableFilter.contains(_groupFilter)) {
              availableFilter.add(_groupFilter);
            }
            return <PopupMenuEntry<VoidCallback>>[
              ...availableFilter.map(
                (e) => CheckedPopupMenuItem<VoidCallback>(
                  value: () => _groupFilterNotifier.value = e,
                  checked: e == _groupFilter,
                  child: Text(e.name(loc)),
                ),
              ),
              //              const Divider(),
              PopupMenuItem(
                value: () async {
                  final groupFilter = await Navigator.of(context).push(
                    GroupListFlat.route(
                      _groupFilter.groups.map((e) => e.group).toSet(),
                    ),
                  );
                  if (groupFilter == null) {
                    return;
                  }
                  if (groupFilter.isEmpty) {
                    _groupFilterNotifier.value = GroupFilter.defaultGroupFilter;
                    return;
                  }
                  _createGroupFilter(loc, groupFilter);
                },
                child: ListTile(
                  leading: const Icon(AppIcons.folder),
                  title: Text(loc.filterCustomize),
                ),
              ),
            ];
          },
        ),
        IconButton(
          icon: const Icon(AppIcons.search),
          tooltip: loc.searchButtonLabel,
          onPressed: () {
            setState(() {
              _filteredEntries = _allEntries;
            });
          },
        ),
        StreamBuilder<CloudStatus?>(
          stream: context.watch<AuthPassCloudBloc>().cloudStatus,
          initialData: null,
          builder: (context, cloudStatusSnapshot) => badges.Badge(
            badgeContent:
                cloudStatusSnapshot.hasData &&
                    cloudStatusSnapshot.data!.messagesUnread > 0
                ? Text(
                    cloudStatusSnapshot.data!.messagesUnread.toString(),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : null,
            showBadge:
                cloudStatusSnapshot.hasData &&
                cloudStatusSnapshot.data!.messagesUnread > 0,
            badgeStyle: badges.BadgeStyle(
              badgeColor: Theme.of(context).colorScheme.primary,
            ),
            position: badges.BadgePosition.topEnd(top: 0, end: 3),
            child: PopupMenuButton<VoidCallback>(
              key: const ValueKey('appBarOverflowMenu'),
              icon: const Icon(AppIcons.more),
              onSelected: (item) {
                item();
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: () async {
                    await Navigator.of(context).push(
                      GroupListFlat.route(
                        {},
                        groupListMode: GroupListMode.manage,
                      ),
                    );
                    //                if (group != null) {
                    //                  _createGroupFilter({group});
                    //                }
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.groups),
                    title: Text(loc.manageGroups),
                  ),
                ),
                ...?_buildAuthPassCloudMenuItems(
                  context,
                  cloudStatusSnapshot.data,
                ),
                ...AppBarMenu.createDefaultPopupMenuItems(
                  context,
                  kdbxBloc.openedFiles,
                ),
                PopupMenuItem(
                  value: () {
                    Provider.of<Analytics>(
                      context,
                      listen: false,
                    ).events.trackActionPressed(action: 'lockFiles');
                    Provider.of<KdbxBloc>(
                      context,
                      listen: false,
                    ).closeAllFiles(clearQuickUnlock: false);
                    Navigator.of(
                      context,
                      rootNavigator: true,
                    ).pushAndRemoveUntil(
                      LockedScreen.route(),
                      (_) => false,
                    );
                  },
                  child: ListTile(
                    leading: const Icon(AppIcons.lock),
                    title: Text(loc.lockFiles),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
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

  void _showAllForPicker() {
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
    setState(() {
      _autofillMatchedByUrl = false;
      _filterQuery = null;
      _filteredEntries = null;
    });
  }

  AppBar _buildFilterAppBar(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final canGoBack =
        widget.picker == null ||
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
          onEditingComplete: widget.picker == null ? null : _pickSelected,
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

  int _updateFilterQuery(String newQuery) {
    if (widget.picker != null && newQuery.isEmpty) {
      _cancelFilter();
      return _filteredEntries!.length;
    }
    // a text search replaces whatever the url matcher put on screen.
    _autofillMatchedByUrl = false;
    final entries = PasswordListFilterIsolateRunner.filterEntries(
      widget.appData,
      _allEntries!,
      newQuery,
    );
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

  int _showFilteredEntries(String query, List<EntryViewModel> entries) {
    setState(() {
      _filterQuery = query;
      _filteredEntries = entries;
      if (_filteredEntries!.isNotEmpty &&
          (widget.picker != null ||
              widget.selectedEntry == null ||
              !_filteredEntries!
                  .map((e) => e.entry)
                  .contains(widget.selectedEntry))) {
        _selectEntry(
          _filteredEntries!.first.entry,
          EntrySelectionType.passiveHighlight,
        );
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

  List<Widget>? _buildGroupFilterPrefix() {
    if (_groupFilter == GroupFilter.defaultGroupFilter) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    return [
      MaterialBanner(
        backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
        content: Text(_groupFilter.name(loc)),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              _groupFilterNotifier.value = GroupFilter.defaultGroupFilter;
            },
            child: Text(loc.clear),
          ),
        ],
      ),
    ];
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
                text: loc.autofillPrompt,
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
        );
    if (localFiles3.isNotEmpty && _dismissedLocalFilesReady) {
      final file = localFiles3.first;
      final analytics = context.watch<Analytics>();
      analytics.events.trackBackupBanner(BannerAction.shown);
      return [
        BackupBanner(
          loc.backupWarningMessage(file.key.displayName),
          backupWidget: SaveFileAsDialogButton(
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
    final isOff = AuthPassPlatform.isIOS
        ? _iosAutofillEnabled == false
        : _autofillStatus == AutofillServiceStatus.disabled;
    if (!isOff) {
      return null;
    }
    if (_dismissedAutofillSuggestion == true) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    final analytics = context.watch<Analytics>();
    return [
      MaterialBanner(
        content: Text(loc.enableAutofillSuggestionBanner),
        actions: [
          TextButton(
            onPressed: () async {
              await context.read<AppDataBloc>().update((builder, data) {
                builder.dismissedAutofillSuggestion = true;
              });
              analytics.events.trackAutofillBanner(BannerAction.dismissed);
            },
            child: Text(loc.dismissAutofillSuggestionBannerButton),
          ),
          TextButton(
            onPressed: () async {
              if (AuthPassPlatform.isIOS) {
                await context
                    .read<KdbxBloc>()
                    .autofillIdentities
                    .requestEnable();
              } else if (AndroidPopupSession.isLauncher) {
                await Navigator.of(context).push(PreferencesScreen.route());
              } else {
                await AutofillService().requestSetAutofillService();
              }
              await _updateAutofillPrefs();
              analytics.events.trackAutofillBanner(BannerAction.saved);
            },
            child: Text(
              AndroidPopupSession.isLauncher
                  ? loc.androidAutofillSetup
                  : loc.enableAutofillSuggestionBannerButton,
            ),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final entries = _filteredEntries ?? _allEntries;
    final picking = widget.picker != null;
    final showAll = picking && _autofillMatchedByUrl;
    final listPrefix = [
      if (!picking) ...[
        if (AndroidPopupSession.isLauncher) ...[
          ...?_buildBackupWarningBanners(),
          ...?_buildAutofillSuggestBanners(),
        ] else ...[
          ...?_buildBackupWarningBanners() ?? _buildAutofillSuggestBanners(),
        ],
        ...?_buildGroupFilterPrefix(),
        ...?_buildAutofillListPrefix(),
        ...?_buildListPrefix(),
      ],
      if ((widget.isAutofillSelector || picking) && entries!.isEmpty) ...[
        Text(AppLocalizations.of(context).autofillSearchEmpty),
      ],
    ];
    if (listPrefix.isEmpty && !picking) {
      listPrefix.add(
        DiacMaterialBanner(
          diac: Provider.of<DiacBloc>(context),
        ),
      );
    }

    final kdbxBloc = Provider.of<KdbxBloc>(context);
    final loc = AppLocalizations.of(context);
    return Actions(
      dispatcher: LoggingActionDispatcher(),
      actions: {
        SearchIntent: SearchAction(this),
      },
      child: Scaffold(
        appBar: _filteredEntries == null
            ? _buildDefaultAppBar(context)
            : _buildFilterAppBar(context),
        // Flutter does not tell Android about a drawer, so Back would close the
        // app. After dragging it shut, Android can still take it for open. The
        // next Back then goes to Flutter, which closes the app itself.
        onDrawerChanged: (open) =>
            NavigationNotification(canHandlePop: open).dispatch(context),
        drawer: picking
            ? null
            : Drawer(
                child: PasswordListDrawer(
                  initialSelection: _groupFilter.groups
                      .map((e) => e.group)
                      .toSet(),
                  selectionChanged: (Set<KdbxGroup> selection) {
                    _createGroupFilter(loc, selection);
                  },
                ),
              ),
        body: ProgressOverlay(
          task: task,
          child: _allEntries!.isEmpty && !widget.isAutofillSelector && !picking
              ? NoPasswordsEmptyView(
                  listPrefix: listPrefix,
                  onPrimaryButtonPressed: _createEntry,
                )
              : AuthPassScrollbar(
                  maybePrimary: true,
                  builder: (context, scrollController) => ListView.builder(
                    controller: _scrollController = scrollController,
                    padding: EdgeInsets.only(
                      // Otherwise the add button covers those of the last row.
                      bottom:
                          MediaQuery.paddingOf(context).bottom +
                          (picking ? 0 : 88),
                    ),
                    itemCount: entries!.length + (showAll ? 2 : 1),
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
                      if (index == entries.length) {
                        return ListTile(
                          // As wide as the icons of the logins above.
                          leading: const SizedBox(
                            width: 36,
                            child: Icon(AppIcons.search),
                          ),
                          title: Text(loc.chromeSearch),
                          onTap: _showAllForPicker,
                        );
                      }

                      final entry = entries[index];

                      final openedFile = kdbxBloc.fileForKdbxFile(
                        entry.entry.file,
                      );
                      final fileColor = openedFile.openedFile.color;
                      //                _logger.finer('listview item. selectedEntry: ${widget.selectedEntry}');
                      return PasswordEntryListTileWrapper(
                        key: picking && entry.entry == widget.selectedEntry
                            ? _selectedKey
                            : null,
                        entry: entry,
                        fileColor: fileColor,
                        filterQuery: _filterQuery,
                        selectedEntry: widget.selectedEntry,
                        onEntrySelected: _selectEntry,
                        canCopy: !picking,
                        showCopyButtons: !picking && !widget.isAutofillSelector,
                      );
                    },
                  ),
                ),
        ),
        floatingActionButton:
            _allEntries!.isEmpty ||
                _filterQuery != null ||
                widget.isAutofillSelector ||
                picking
            ? null
            : _knowsWhereToAdd
            ? FloatingActionButton(
                tooltip: loc.addNewPassword,
                onPressed: _createEntry,
                child: const Icon(AppIcons.add),
              )
            : _AddEntryMenu(
                files: kdbxBloc.openedFiles.values,
                requests: _addMenuRequests,
                onSelected: (file) => _selectEntry(
                  kdbxBloc.createEntry(file: file.kdbxFile),
                  EntrySelectionType.activeOpen,
                ),
              ),
      ),
    );
  }

  bool get _knowsWhereToAdd =>
      widget.kdbxBloc.openedFiles.length == 1 ||
      _groupFilter.groups.length == 1;

  void _createEntry() {
    final group = _groupFilter.groups.firstOrNull?.group;
    if (group?.isRemovedByMerge == true) {
      return;
    }
    final entry = widget.kdbxBloc.createEntry(file: group?.file, group: group);
    _selectEntry(entry, EntrySelectionType.activeOpen);
  }

  /// Does what the add button does, also while a search hides it.
  void _addEntry() {
    final route = ModalRoute.of(context);
    if (widget.isAutofillSelector ||
        widget.picker != null ||
        // On a phone the open entry covers the list.
        route?.isCurrent == false) {
      return;
    }
    if (route?.willHandlePopInternally == true) {
      // Closes the drawer.
      Navigator.of(context).pop();
    }
    if (_knowsWhereToAdd || _allEntries!.isEmpty) {
      _createEntry();
      return;
    }
    _cancelFilter();
    // The button comes back with the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _addMenuRequests.open();
      }
    });
  }

  void _createGroupFilter(AppLocalizations loc, Set<KdbxGroup> groupFilter) {
    _groupFilterNotifier.value = _filterForGroups(loc, groupFilter);
    if (groupFilter.isEmpty) {
      return;
    }
    _filteredEntries = null;
    _autofillMatchedByUrl = false;
    _filterTextEditingController.text = CharConstants.empty;
  }

  GroupFilter _filterForGroups(
    AppLocalizations loc,
    Set<KdbxGroup> groupFilter,
  ) {
    if (groupFilter.isEmpty) {
      return GroupFilter.defaultGroupFilter;
    }
    final name = groupFilter.length == 1
        ? loc.passwordFilterPrefixForOneGroup(
            groupFilter.first.name.get().toString(),
          )
        : loc.passwordFilterPrefixForMultipleGroups(groupFilter.length);
    return GroupFilter(
      groups: groupFilter
          .map((g) => GroupFilterEntry(group: g, isRecursive: true))
          .toList(),
      showRecycleBin: false,
      showActive: true,
      name: name,
    );
  }

  List<PopupMenuItem<VoidCallback>>? _buildAuthPassCloudMenuItems(
    BuildContext context,
    CloudStatus? cloudStatus,
  ) {
    final bloc = context.read<AuthPassCloudBloc>();
    if (bloc.featureFlags.authpassCloud != true) {
      return null;
    }
    final loc = AppLocalizations.of(context);
    if (bloc.tokenStatus == TokenStatus.confirmed) {
      return [
        PopupMenuItem(
          value: () {
            Navigator.of(
              context,
              rootNavigator: true,
            ).push(CloudMailboxTabScreen.route());
          },
          child: ListTile(
            leading: badges.Badge(
              badgeContent:
                  cloudStatus != null && cloudStatus.messagesUnread > 0
                  ? Text(
                      cloudStatus.messagesUnread.toString(),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : null,
              showBadge: cloudStatus != null && cloudStatus.messagesUnread > 0,
              badgeStyle: badges.BadgeStyle(
                badgeColor: Theme.of(context).colorScheme.primary,
              ),
              child: const Icon(AppIcons.cloud),
            ),
            title: Text(loc.menuItemAuthPassCloudMailboxes),
          ),
        ),
      ];
    } else {
      return [
        PopupMenuItem(
          value: () {
            Navigator.of(
              context,
              rootNavigator: true,
            ).push(AuthPassCloudAuthScreen.route());
          },
          child: ListTile(
            leading: const Icon(AppIcons.cloud),
            title: Text(loc.menuItemAuthPassCloudAuthenticate),
          ),
        ),
      ];
    }
  }
}

class _AddMenuRequests extends ChangeNotifier {
  void open() => notifyListeners();
}

/// The add button while several databases are open. Asks for one of them.
///
/// Whether it is open is kept here, so that a search which removes the button
/// also closes the menu.
class _AddEntryMenu extends StatefulWidget {
  const _AddEntryMenu({
    required this.files,
    required this.requests,
    required this.onSelected,
  });

  final Iterable<KdbxOpenedFile> files;
  final _AddMenuRequests requests;
  final void Function(KdbxOpenedFile file) onSelected;

  @override
  State<_AddEntryMenu> createState() => _AddEntryMenuState();
}

class _AddEntryMenuState extends State<_AddEntryMenu> {
  final _isOpen = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    widget.requests.addListener(_open);
  }

  @override
  void dispose() {
    widget.requests.removeListener(_open);
    _isOpen.dispose();
    super.dispose();
  }

  void _open() => _isOpen.value = true;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: _isOpen,
      builder: (context, isOpen, _) => SpeedDial(
        openCloseDial: _isOpen,
        tooltip: isOpen
            ? CharConstants.empty
            : AppLocalizations.of(context).addNewPassword,
        overlayColor: colors.surface,
        children: widget.files
            .map(
              (file) => SpeedDialChild(
                label: file.fileSource.displayName,
                child: file.fileSource.displayIcon.iconData.widget(),
                labelBackgroundColor: colors.surfaceContainerHigh,
                backgroundColor: file.openedFile.colorCode == null
                    ? null
                    : Color(file.openedFile.colorCode!),
                onTap: () => widget.onSelected(file),
              ),
            )
            .toList(),
        child: Icon(isOpen ? AppIcons.close : AppIcons.add),
      ),
    );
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

class PasswordEntryListTileWrapper extends StatelessWidget {
  const PasswordEntryListTileWrapper({
    super.key,
    required this.entry,
    required this.selectedEntry,
    required this.fileColor,
    required String? filterQuery,
    required this.onEntrySelected,
    this.canCopy = true,
    this.showCopyButtons = true,
  }) : _filterQuery = filterQuery;

  final EntryViewModel entry;
  final KdbxEntry? selectedEntry;
  final Color? fileColor;
  final String? _filterQuery;
  final OnEntrySelected onEntrySelected;

  /// Whether swiping copies the password or username.
  final bool canCopy;

  final bool showCopyButtons;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final commonFields = Provider.of<CommonFields>(context);
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Container(
        decoration: selectedEntry != entry.entry
            ? (fileColor == null
                  ? null
                  : BoxDecoration(
                      border: Border(
                        left: BorderSide(color: fileColor!, width: 4),
                      ),
                    ))
            : BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                border: Border(
                  right: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 4,
                  ),
                  left: fileColor == null
                      ? BorderSide.none
                      : BorderSide(color: fileColor!, width: 4),
                ),
              ),
        child: PasswordEntryTile(
          vm: entry,
          isSelected: entry.entry == selectedEntry,
          filterQuery: _filterQuery,
          onTap: () {
            //                      Navigator.of(context).push(EntryDetailsScreen.route(entry: entry));
            onEntrySelected(entry.entry, EntrySelectionType.activeOpen);
          },
          trailing: showCopyButtons
              ? (hovered) => _copyButtons(
                  context,
                  showUsername: hovered || entry.entry == selectedEntry,
                )
              : null,
        ),
      ),
    );
    if (!canCopy) {
      return row;
    }
    return Semantics(
      customSemanticsActions: {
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
      },
      child: Dismissible(
        key: ValueKey(entry.entry.uuid),
        resizeDuration: null,
        background: Container(
          alignment: Alignment.centerLeft,
          color: theme.colorScheme.primaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(AppIcons.key),
              const SizedBox(height: 4),
              Text(loc.swipeCopyPassword),
            ],
          ),
        ),
        secondaryBackground: Container(
          alignment: Alignment.centerRight,
          color: theme.colorScheme.secondaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(AppIcons.user),
              const SizedBox(height: 4),
              Text(loc.swipeCopyUsername),
            ],
          ),
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.endToStart) {
            await _copyUsername(context, commonFields, loc);
          } else {
            await _copyPassword(context, commonFields, loc);
          }
          return false;
        },
        child: row,
      ),
    );
  }

  List<Widget> _copyButtons(
    BuildContext context, {
    required bool showUsername,
  }) {
    final loc = AppLocalizations.of(context);
    final commonFields = Provider.of<CommonFields>(context);
    final getString = entry.entry.getString;
    return [
      if (showUsername &&
          !getString(commonFields.userName.key).isNullOrEmpty()) ...[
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
      if (KdbxTotp.preferredField(getString) case final key?) ...[
        IconButton(
          icon: const Icon(AppIcons.timer),
          tooltip: loc.entryCopyValue(loc.entryCode),
          onPressed: () => _copyCode(context, key),
        ),
      ],
      if (!getString(commonFields.password.key).isNullOrEmpty()) ...[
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
    await Clipboard.setData(ClipboardData(text: totp.code));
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
    await Clipboard.setData(
      ClipboardData(text: stringValue.getText() ?? CharConstants.empty),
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
    await Clipboard.setData(
      ClipboardData(text: stringValue.getText() ?? CharConstants.empty),
    );
    // ignore: use_build_context_synchronously
    context.showSnackBar(loc.doneCopiedPassword);
    // ignore: use_build_context_synchronously
    context.read<Analytics>().events.trackCopyPassword(action: analyticsAction);
  }
}

class NoPasswordsEmptyView extends StatelessWidget {
  const NoPasswordsEmptyView({
    super.key,
    this.onPrimaryButtonPressed,
    this.listPrefix,
  });

  final List<Widget>? listPrefix;
  final VoidCallback? onPrimaryButtonPressed;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.max,
      children: <Widget>[
        ...?listPrefix,
        Expanded(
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
    required this.filterQuery,
    this.onTap,
    this.trailing,
  });

  final EntryViewModel vm;
  final bool isSelected;
  final String? filterQuery;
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

  Widget _defaultIcon(Color? fgColor, ThemeData theme, double size) =>
      EntryIcon.defaultIcon(vm, fgColor, theme, size);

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
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size! * 1.5;
    final loc = AppLocalizations.of(context);
    _logger.info(
      'devicePixelRatio: ${MediaQuery.of(context).devicePixelRatio}',
    );

    final icon = EntryIcon(
      vm: vm,
      size: size,
      fallback: (context) => _defaultIcon(fgColor, theme, size),
    );

    return InkWell(
      onTap: widget.onTap,
      onHover: (hovered) => setState(() => _hovered = hovered),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16),
            child: icon,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  DefaultTextStyle(
                    style: theme.textTheme.titleMedium!.copyWith(
                      fontWeight: FontWeight.normal,
                      color: fgColor,
                    ),
                    child: Text.rich(
                      _highlightFilterQuery(
                            vm.label?.nullIfBlank(),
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
                      _highlightFilterQuery(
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
                  ...?vm.groupNames.length < 2
                      ? null
                      : [
                          Row(
                            children: [
                              Icon(
                                AppIcons.folder,
                                size: 12,
                                color: secondaryColor,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  vm.groupNames
                                      .sublist(1)
                                      .join(CharConstants.chevronRight),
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
          ...?widget.trailing?.call(_hovered),
        ],
      ),
    );
  }

  InlineSpan? _highlightFilterQuery(String? text, ColorScheme colors) {
    if (text == null) {
      return null;
    }
    final filterQuery = widget.filterQuery;
    if (filterQuery == null || filterQuery.isEmpty) {
      return TextSpan(text: text);
    }
    final lcText = text.toLowerCase();
    final lcFilterTerms = filterQuery.toLowerCase().split(CharConstants.space);
    final filterRegexp = RegExp(
      lcFilterTerms.map((e) => RegExp.escape(e)).join('|'),
    );
    var previousMatchEnd = 0;
    final spans = <TextSpan>[];
    for (final match in filterRegexp.allMatches(lcText)) {
      spans.add(TextSpan(text: text.substring(previousMatchEnd, match.start)));
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: colors.onSearchMatch,
            backgroundColor: colors.searchMatch,
          ),
        ),
      );
      previousMatchEnd = match.end;
    }
    if (previousMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(previousMatchEnd)));
    }
    return TextSpan(children: spans);
  }
}

class EntryIcon extends StatelessWidget {
  const EntryIcon({
    super.key,
    required this.vm,
    required this.fallback,
    required this.size,
  });

  final EntryViewModel vm;
  final double size;
  final Widget Function(BuildContext context) fallback;

  static final newLineRegexp = RegExp(r'[\r\n]');

  @override
  Widget build(BuildContext context) {
    final env = context.watch<Env>();
    final appData = context.watch<AppData>();
    if (!(appData.fetchWebsiteIcons ??
        env.featureFetchWebsiteIconEnabledByDefault)) {
      return fallback(context);
    }

    final url = vm.website?.trim();

    if (url == null) {
      return fallback(context);
    }

    if (url.contains(newLineRegexp)) {
      // If the url field contains a new line, it's definitely not a URL.
      // So to avoid spilling secrets over the network, ignore it altogether.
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
