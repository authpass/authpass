import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/tree_change.dart';
import 'package:authpass/bloc/kdbx/vault_history.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Somewhere in the open vaults, whose entries the list shows.
@immutable
sealed class Place {
  const Place();

  /// What the list shows here.
  Iterable<KdbxEntry> entries(List<KdbxFile> files);

  /// What a search here goes through.
  Iterable<KdbxEntry> searched(List<KdbxFile> files) => entries(files);

  /// Where a new entry goes. Null if somebody has to choose a vault first.
  KdbxGroup? get target => null;

  /// Whether this place still exists.
  bool isIn(List<KdbxFile> files) => true;

  String name(AppLocalizations loc, OpenedKdbxFiles files);

  static Iterable<KdbxEntry> _notDeleted(KdbxFile file) {
    final bin = file.recycleBin;
    return file.body.rootGroup
        .getAllGroups()
        .where((group) => !isInRecycleBin(group, bin))
        .expand((group) => group.entries);
  }

  static bool isInRecycleBin(KdbxGroup group, KdbxGroup? bin) {
    if (bin == null) {
      return false;
    }
    for (KdbxGroup? g = group; g != null; g = g.parent) {
      if (g == bin) {
        return true;
      }
    }
    return false;
  }
}

/// Everything in all open vaults which was not deleted.
class AllEntries extends Place {
  const AllEntries();

  @override
  Iterable<KdbxEntry> entries(List<KdbxFile> files) =>
      files.expand(Place._notDeleted);

  @override
  String name(AppLocalizations loc, OpenedKdbxFiles files) => files.length == 1
      ? files.values.single.fileSource.displayName
      : loc.placeAllEntries;

  @override
  bool operator ==(Object other) => other is AllEntries;

  @override
  int get hashCode => (AllEntries).hashCode;
}

/// The entries with a star in all open vaults.
class Favorites extends Place {
  const Favorites();

  @override
  Iterable<KdbxEntry> entries(List<KdbxFile> files) =>
      files.expand(Place._notDeleted).where((entry) => entry.isFavorite);

  @override
  String name(AppLocalizations loc, OpenedKdbxFiles files) =>
      loc.placeFavorites;

  @override
  bool operator ==(Object other) => other is Favorites;

  @override
  int get hashCode => (Favorites).hashCode;
}

/// A group, or with its root group a whole vault.
class GroupPlace extends Place {
  const GroupPlace(this.group);

  final KdbxGroup group;

  bool get isVault => group.parent == null;

  bool get isDeleted => Place.isInRecycleBin(group, group.file.recycleBin);

  /// The groups which the list shows before the entries. A vault shows all
  /// its entries instead.
  List<KdbxGroup> get subgroups => isVault ? const [] : sortedGroups(group);

  @override
  Iterable<KdbxEntry> entries(List<KdbxFile> files) =>
      isVault ? Place._notDeleted(group.file) : group.entries;

  @override
  Iterable<KdbxEntry> searched(List<KdbxFile> files) =>
      isVault ? entries(files) : group.getAllEntries();

  @override
  KdbxGroup get target => isDeleted ? group.file.body.rootGroup : group;

  @override
  bool isIn(List<KdbxFile> files) =>
      files.contains(group.file) && group.isInTree;

  @override
  String name(AppLocalizations loc, OpenedKdbxFiles files) => isVault
      ? files.entries
                .where((file) => file.value.kdbxFile == group.file)
                .firstOrNull
                ?.key
                .displayName ??
            loc.unnamedGroupPlaceholder
      : groupName(loc, group);

  @override
  bool operator ==(Object other) => other is GroupPlace && other.group == group;

  @override
  int get hashCode => group.hashCode;
}

String groupName(AppLocalizations loc, KdbxGroup group) =>
    group.name.get()?.nullIfBlank() ?? loc.unnamedGroupPlaceholder;

/// The names of the groups down to [group], without that of the vault.
List<String> groupPath(AppLocalizations loc, KdbxGroup group) => [
  if (group.parent case final parent?) ...[
    ...groupPath(loc, parent),
    groupName(loc, group),
  ],
];

/// The groups in [parent] by name, with the recycle bin at the end.
List<KdbxGroup> sortedGroups(KdbxGroup parent) {
  final bin = parent.file.recycleBin;
  String key(KdbxGroup group) =>
      foldForSorting(group.name.get() ?? CharConstants.empty);
  return parent.groups.toList()..sort(
    (a, b) => (a == bin) != (b == bin)
        ? (a == bin ? 1 : -1)
        : key(a).compareTo(key(b)),
  );
}

/// How much of the main navigation is always visible.
enum MainLayout {
  /// Tabs at the bottom, and one thing at a time.
  phone,

  /// A bar at the side, and the entry beside the list.
  rail,

  /// Also all vaults and groups.
  panel;

  static MainLayout of(BuildContext context) {
    final Size(:width, :height) = MediaQuery.sizeOf(context);
    final twoColumns = height < Breakpoints.low
        ? Breakpoints.twoColumnsIfLow
        : Breakpoints.twoColumns;
    return width >= Breakpoints.threeColumns
        ? panel
        : width >= twoColumns
        ? rail
        : phone;
  }
}

/// What fills the app beside or above the main navigation.
enum AppSection {
  entries,

  /// What happened in a vault.
  history,

  /// Only for somebody who is signed in to AuthPass Cloud.
  mail,
  generator,
  settings,
}

/// The parts of the page about a vault.
enum VaultPage {
  overview,

  /// The entries which have the same password as others.
  shared,

  /// The entries whose password is easy to guess.
  easy,

  /// How much work it is to guess the master password.
  protection,
  format,

  /// Saves the entries as a CSV file.
  export,
}

/// What the settings are divided into.
enum SettingsPage {
  cloudAccount,
  setup,
  security,
  autofill,
  appearance,
  search,
  vaults,

  /// The accounts of all storages but AuthPass Cloud.
  storageAccounts,

  /// One of them, see [AppNavigation.storageAccount]. Belongs to
  /// [storageAccounts].
  storageAccount,

  /// Belongs to [vaults] and [cloudAccount], which both lead there.
  cloudAttachments,

  /// Belongs to [cloudAccount].
  cloudDevices,

  /// Belongs to [cloudAccount].
  cloudAddress,

  /// Belongs to [cloudAccount].
  cloudDelete,
  help;

  /// Where Back leads from [cloudAttachments], if this page was open before.
  static SettingsPage backFromAttachments(SettingsPage? before) =>
      before == cloudAccount ? cloudAccount : vaults;
}

/// Where in the app somebody is. All layouts share it, so that turning the
/// device or resizing the window changes nothing.
class AppNavigation extends ChangeNotifier {
  AppNavigation({this.hasUnsavedEdit});

  /// The one of the main screen, if that is there. A route above it needs this
  /// before it locks the vaults, for example the settings which the menu of a
  /// Mac opens.
  static AppNavigation? current;

  /// Whether the open entry has changes which going away would lose.
  final bool Function()? hasUnsavedEdit;

  AppSection get section => _section;
  AppSection _section = AppSection.entries;

  Place get place => _place;
  Place _place = const AllEntries();

  /// The places which Back leads to, the next one last.
  final List<Place> _history = [];

  /// The open page of the settings, or null for their overview.
  SettingsPage? get settingsPage => _settingsPage;
  SettingsPage? _settingsPage;

  /// The page which led to [SettingsPage.cloudAttachments].
  SettingsPage get beforeAttachments => _beforeAttachments;
  SettingsPage _beforeAttachments = SettingsPage.vaults;

  void showSettingsPage(SettingsPage? page) {
    if (_settingsPage != page || _settingsVault != null) {
      if (page == SettingsPage.cloudAttachments) {
        _beforeAttachments = SettingsPage.backFromAttachments(_settingsPage);
      }
      _settingsPage = page;
      _settingsVault = null;
      _vaultPage = VaultPage.overview;
      _beforeVault = null;
      notifyListeners();
    }
  }

  /// The `CloudStorageProvider.id` for [SettingsPage.storageAccount].
  String? get storageAccount => _storageAccount;
  String? _storageAccount;

  /// Leads to the page about the account with [id].
  void showStorageAccount(@NonNls String id) {
    _storageAccount = id;
    showSettingsPage(SettingsPage.storageAccount);
  }

  /// The vault whose page is open in the settings.
  FileSource? get settingsVault => _settingsVault;
  FileSource? _settingsVault;

  /// The open part of the page about the vault.
  VaultPage get vaultPage => _vaultPage;
  VaultPage _vaultPage = VaultPage.overview;

  /// Where Back leads from the page about a vault, if not to the settings.
  ({AppSection section, SettingsPage? page})? _beforeVault;

  /// Leads to the page about [vault].
  void showVault(FileSource vault) {
    if (_section != AppSection.settings ||
        _settingsPage == SettingsPage.cloudAccount ||
        _settingsPage == SettingsPage.storageAccount) {
      _beforeVault = (section: _section, page: _settingsPage);
    }
    _section = AppSection.settings;
    _settingsPage = SettingsPage.vaults;
    _settingsVault = vault;
    _vaultPage = VaultPage.overview;
    notifyListeners();
  }

  void showVaultPage(VaultPage page) {
    if (_vaultPage != page) {
      _vaultPage = page;
      notifyListeners();
    }
  }

  /// The vault on the open page is somewhere else now.
  void vaultMoved(FileSource vault) {
    if (_settingsVault != null) {
      _settingsVault = vault;
      notifyListeners();
    }
  }

  /// Back from the page about a vault to where somebody was before.
  void leaveVault() {
    _settingsVault = null;
    _vaultPage = VaultPage.overview;
    if (_beforeVault case (:final section, :final page)) {
      _section = section;
      _settingsPage = page;
    }
    _beforeVault = null;
    notifyListeners();
  }

  /// The address whose mail is shown, or null for all of it.
  String? get mailAddress => _mailAddress;
  String? _mailAddress;

  /// The mail which is open.
  EmailMessage? get openMail => _openMail;
  EmailMessage? _openMail;

  /// Leads to the mail to one [address], or to all of it.
  void showMail([@NonNls String? address]) {
    _section = AppSection.mail;
    _mailAddress = address;
    _openMail = null;
    notifyListeners();
  }

  /// Opens [mail] from what is shown, or closes the open one.
  void setOpenMail(EmailMessage? mail) {
    if (_openMail?.id != mail?.id) {
      _openMail = mail;
      notifyListeners();
    }
  }

  /// The next user has other mail.
  void forgetMail() {
    if (_section != AppSection.mail &&
        _mailAddress == null &&
        _openMail == null) {
      return;
    }
    _mailAddress = null;
    _openMail = null;
    if (_section == AppSection.mail) {
      _section = AppSection.entries;
    }
    notifyListeners();
  }

  /// The vault whose history is shown.
  FileSource? get historyVault => _historyVault;
  FileSource? _historyVault;

  /// The [VaultEvent.id] of what is open there.
  Object? get openEvent => _openEvent;
  Object? _openEvent;

  void showHistory(FileSource vault) {
    _section = AppSection.history;
    _historyVault = vault;
    _openEvent = null;
    notifyListeners();
  }

  void setOpenEvent(Object? id) {
    if (_openEvent != id) {
      _openEvent = id;
      notifyListeners();
    }
  }

  KdbxEntry? _entryToOpen;
  KdbxEntry? _entryToEdit;

  /// Leads to the entries, where the list opens [entry], or its form to [edit]
  /// it.
  void showEntry(KdbxEntry entry, {bool edit = false}) {
    _section = AppSection.entries;
    _entryToOpen = entry;
    _entryToEdit = edit ? entry : null;
    notifyListeners();
  }

  /// The entry for [showEntry], once.
  KdbxEntry? takeEntryToOpen() {
    final entry = _entryToOpen;
    _entryToOpen = null;
    return entry;
  }

  /// Whether [entry] should open with its form, once.
  bool takeEditing(KdbxEntry entry) {
    final edit = _entryToEdit == entry;
    _entryToEdit = null;
    return edit;
  }

  bool get canGoBack => _section != AppSection.entries || _history.isNotEmpty;

  void showSection(AppSection section) {
    if (_section != section) {
      _section = section;
      // Whoever comes back to the page of a vault then, comes from there.
      _beforeVault = null;
      notifyListeners();
    }
  }

  void go(Place place) {
    if (place != _place) {
      final visited = _history.indexOf(place);
      if (place is AllEntries) {
        _history.clear();
      } else if (visited >= 0) {
        _history.removeRange(visited, _history.length);
      } else {
        _history.add(_place);
      }
      _place = place;
      if (place is GroupPlace) {
        _showInTree(place.group);
      }
    } else if (_section == AppSection.entries) {
      return;
    }
    _section = AppSection.entries;
    notifyListeners();
  }

  /// Leads to the entries, and from there to all of them.
  void showEntries() {
    if (_section != AppSection.entries) {
      showSection(AppSection.entries);
    } else {
      go(const AllEntries());
    }
  }

  void _showInTree(KdbxGroup group) {
    for (var g = group.parent; g != null; g = g.parent) {
      _expanded.add(g.uuid);
    }
  }

  final Set<KdbxUuid> _expanded = {};

  /// Whether the tree shows the groups in [group].
  bool isExpanded(KdbxGroup group) => _expanded.contains(group.uuid);

  void toggleExpanded(KdbxGroup group) {
    if (!_expanded.remove(group.uuid)) {
      _expanded.add(group.uuid);
    }
    notifyListeners();
  }

  /// What is selected to be moved or deleted together, or null while nobody
  /// selects anything. It stays while going to other groups.
  Set<KdbxObject>? _selection;

  bool get isSelecting => _selection != null;

  Set<KdbxObject> get selection => _selection ?? const {};

  /// Starts selecting if necessary, and adds [objects].
  void select(Iterable<KdbxObject> objects) {
    _selection = {...selection, ...objects};
    notifyListeners();
  }

  /// Without anything left, this ends selecting.
  void deselect(Iterable<KdbxObject> objects) {
    final left = selection.difference(objects.toSet());
    _selection = left.isEmpty ? null : left;
    notifyListeners();
  }

  void toggleSelected(KdbxObject object) =>
      selection.contains(object) ? deselect([object]) : select([object]);

  void stopSelecting() {
    if (_selection != null) {
      _selection = null;
      notifyListeners();
    }
  }

  /// The group whose name is a text field in the tree.
  KdbxGroup? get renaming => _renaming;
  KdbxGroup? _renaming;

  void startRenaming(KdbxGroup group) {
    if (_renaming != group) {
      _hasRenameField = false;
    }
    _renaming = group;
    _showInTree(group);
    notifyListeners();
  }

  void stopRenaming() {
    if (_renaming != null) {
      _renaming = null;
      _hasRenameField = false;
      notifyListeners();
    }
  }

  /// Whether the text field for [renaming] is there. The tree only builds what
  /// is visible.
  bool get hasRenameField => _hasRenameField;
  bool _hasRenameField = false;

  void renameFieldAppeared() => _hasRenameField = true;

  /// The text field for [group] went away with its tree. Nobody else has to
  /// know.
  void renameFieldDisappeared(KdbxGroup group) {
    if (_renaming == group) {
      _renaming = null;
      _hasRenameField = false;
    }
  }

  /// Where something was moved to, the last one first.
  List<KdbxGroup> get recentTargets => List.unmodifiable(_recentTargets);
  final List<KdbxGroup> _recentTargets = [];

  void addRecentTarget(KdbxGroup group) {
    _recentTargets
      ..remove(group)
      ..insert(0, group);
    if (_recentTargets.length > 3) {
      _recentTargets.removeLast();
    }
  }

  /// What the shortcut for undo reverts, the last one last. The message is what
  /// the user was told about it.
  final List<({TreeChange change, String message})> _changes = [];

  void addChange(TreeChange change, String message) {
    _changes.add((change: change, message: message));
    if (_changes.length > 50) {
      _changes.removeAt(0);
    }
  }

  void removeChange(TreeChange change) =>
      _changes.removeWhere((item) => item.change == change);

  ({TreeChange change, String message})? get lastChange => _changes.lastOrNull;

  /// Goes to [parent] if this shows something in [group], which was in there
  /// until it was deleted.
  void leaveGroup(
    KdbxGroup group,
    KdbxGroup parent, {
    required bool isOnlyVault,
  }) {
    bool isInside(Place place) =>
        place is GroupPlace &&
        (place.group == group || place.group.isInGroup(group));
    if (isInside(_place)) {
      final place = GroupPlace(parent);
      final section = _section;
      go(place.isVault && isOnlyVault ? const AllEntries() : place);
      _section = section;
    }
    _history.removeWhere(isInside);
  }

  /// First from another section to the entries, then to the previous place.
  /// What is open in the mail or in the history comes before that.
  void back() {
    final inMail = _section == AppSection.mail;
    if (inMail && _openMail != null) {
      _openMail = null;
    } else if (inMail && _mailAddress != null) {
      _mailAddress = null;
    } else if (_section == AppSection.history && _openEvent != null) {
      _openEvent = null;
    } else if (_section != AppSection.entries) {
      _section = AppSection.entries;
    } else if (_history.isNotEmpty) {
      _place = _history.removeLast();
    }
    notifyListeners();
  }

  static bool _isMissing(KdbxObject object, List<KdbxFile> files) =>
      !files.contains(object.file) || !object.isInTree;

  /// Whether [leaveMissing] has something to do.
  bool hasMissing(List<KdbxFile> files) =>
      !_place.isIn(files) ||
      [
        ...selection,
        ..._recentTargets,
        ?_renaming,
      ].any((object) => _isMissing(object, files)) ||
      _changes.any((item) => _isGone(item.change, files));

  /// Whether [change] can't be undone, as its vault is closed or as everything
  /// it changed is gone.
  static bool _isGone(TreeChange change, List<KdbxFile> files) =>
      change.isObsolete || !change.files.every(files.contains);

  /// Leaves the places which went away with their vault, or which another
  /// device deleted. The same goes for everything else this remembers.
  void leaveMissing(List<KdbxFile> files) {
    _history.removeWhere((place) => !place.isIn(files));
    _recentTargets.removeWhere((group) => _isMissing(group, files));
    _changes.removeWhere((item) => _isGone(item.change, files));
    if (_renaming case final group? when _isMissing(group, files)) {
      stopRenaming();
    }
    final missing = selection
        .where((object) => _isMissing(object, files))
        .toList();
    if (missing.isNotEmpty) {
      deselect(missing);
    }
    if (!_place.isIn(files)) {
      _place = _history.isEmpty ? const AllEntries() : _history.removeLast();
      notifyListeners();
    }
  }
}
