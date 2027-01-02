import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/second_place_save.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/screens/cloud/cloud_vault.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/ui/widgets/savefile/save_file.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart' show FileInfo;
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart' show KdbxFile;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

final _logger = Logger('second_place_screen');

enum _Page { offer, others, signIn, saving, exists, failed, saved }

/// What somebody chose before [SecondPlaceScreen] opened.
enum SecondPlaceStart {
  /// Nothing yet, so it offers AuthPass Cloud.
  offer,
  cloud,
  others,
}

/// Leads to a second place for a vault which is only on this device. AuthPass
/// Cloud comes first, as it needs nothing but an email address.
class SecondPlaceScreen extends StatefulWidget {
  const SecondPlaceScreen({
    super.key,
    required this.progress,
    this.start = SecondPlaceStart.offer,
  });

  static Route<void> route(
    SetupProgress progress, {
    SecondPlaceStart start = SecondPlaceStart.offer,
  }) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/secondPlace'),
    builder: (_) => SecondPlaceScreen(progress: progress, start: start),
  );

  final SetupProgress progress;
  final SecondPlaceStart start;

  @override
  State<SecondPlaceScreen> createState() => _SecondPlaceScreenState();
}

class _SecondPlaceScreenState extends State<SecondPlaceScreen>
    with FutureTaskStateMixin {
  // Saving can end after somebody left the page.
  late final Analytics _analytics;
  late final KdbxBloc _kdbxBloc;
  late final AuthPassCloudBloc _cloudBloc;

  /// The pages before [_page], to go back to.
  final _history = <_Page>[];
  late _Page _page;

  /// Which page of [CloudSignIn] somebody sees.
  OnboardingStep? _signInStep;

  /// See [VaultSetup.cloudLinkSentAt].
  DateTime? _linkSentAt;

  /// The last one, which this page shows.
  SecondPlaceSave? _saving;
  bool _isGone = false;
  bool _wasOldFileDeleted = false;
  bool _deletingFailed = false;

  @override
  void initState() {
    super.initState();
    _analytics = context.read<Analytics>();
    _kdbxBloc = context.read<KdbxBloc>();
    _cloudBloc = context.read<AuthPassCloudBloc>();
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
    _linkSentAt = widget.progress.setup.cloudLinkSentAt;
    _page = _firstPage();
    _pageSeen();
  }

  @override
  void dispose() {
    _stopShowing();
    super.dispose();
  }

  /// Already when the page starts to go away, as nobody reads it then.
  void _stopShowing() {
    if (!_isGone) {
      _isGone = true;
      _saving?.pages--;
    }
  }

  KdbxFile get _kdbxFile => widget.progress.vault.kdbxFile;

  AuthPassCloudProvider? get _cloud =>
      _cloudBloc.featureFlags.authpassCloud ?? false
      ? _providers.whereType<AuthPassCloudProvider>().firstOrNull
      : null;

  Set<CloudStorageProvider> get _providers =>
      context.read<CloudStorageBloc>().availableCloudStorage;

  /// The system can close AuthPass while somebody reads their email.
  _Page _firstPage() {
    if (_kdbxBloc.secondPlaceSaves[_kdbxFile] case final saving?) {
      if (!_isOutdated(saving)) {
        // Somebody left while it was running.
        _follow(saving);
        return _Page.saving;
      }
      _kdbxBloc.secondPlaceSaves[_kdbxFile] = null;
    }
    if (_cloud == null || widget.start == SecondPlaceStart.others) {
      return _Page.others;
    }
    if (_isWaitingForLink(_linkSentAt)) {
      _addOffer();
      return _Page.signIn;
    }
    if (widget.start == SecondPlaceStart.offer) {
      return _Page.offer;
    }
    if (_cloudBloc.tokenStatus == TokenStatus.confirmed) {
      // Not while the page is being created.
      scheduleMicrotask(() {
        if (mounted) {
          _saveInCloud();
        }
      });
      return _Page.saving;
    }
    return _Page.signIn;
  }

  /// Whether something else happened since nobody looked at how it ended.
  bool _isOutdated(SecondPlaceSave saving) => switch (saving.result) {
    // Back on this device only.
    SecondPlaceOutcome.saved => SetupProgress.isOnlyHere(_vault.fileSource),
    // Signed in for something else, which must not move the vault.
    SecondPlaceOutcome.signInRequired =>
      _cloudBloc.tokenStatus == TokenStatus.confirmed,
    SecondPlaceOutcome.asks =>
      _cloudBloc.tokenStatus != TokenStatus.confirmed ||
          // Perhaps another account.
          !identical(_cloudBloc.signInMarker, saving.there!.signInMarker) ||
          !SetupProgress.isOnlyHere(_vault.fileSource),
    SecondPlaceOutcome.failed || null => false,
  };

  /// So that whoever gives up signing in can choose another place.
  void _addOffer() {
    if (widget.start == SecondPlaceStart.offer) {
      _history.add(_Page.offer);
    }
  }

  /// Whether the last link was sent here and for this vault, and not long ago.
  /// Opening one for the mail, for example, must not move the vault.
  bool _isWaitingForLink(DateTime? sentAt) {
    final createdAt = _cloudBloc.tokenCreatedAt;
    return _cloudBloc.tokenStatus == TokenStatus.created &&
        sentAt != null &&
        createdAt != null &&
        // Storing it can round it.
        createdAt.difference(sentAt).abs() < const Duration(seconds: 1) &&
        SetupProgress.isLinkNew(sentAt, clock.now());
  }

  void _count(OnboardingStep step, OnboardingOutcome outcome) {
    if (widget.progress.setup.isFirst) {
      _analytics.trackOnboarding(step, outcome);
    }
  }

  void _countSignIn(OnboardingStep step, OnboardingOutcome outcome) {
    if (outcome == OnboardingOutcome.seen) {
      _signInStep = step;
    }
    _count(step, outcome);
  }

  /// [CloudSignIn] counts its own.
  void _pageSeen() {
    if (_page == _Page.offer) {
      _count(OnboardingStep.placeChoice, OnboardingOutcome.seen);
    } else if (_page == _Page.exists) {
      _count(OnboardingStep.placeExists, OnboardingOutcome.seen);
    }
  }

  void _show(_Page page, {bool canGoBack = true}) {
    setState(() {
      if (canGoBack) {
        _history.add(_page);
      } else {
        _history.clear();
      }
      _page = page;
    });
    _pageSeen();
  }

  void _countBack() {
    final step = switch (_page) {
      _Page.offer => OnboardingStep.placeChoice,
      _Page.signIn => _signInStep,
      _Page.exists => OnboardingStep.placeExists,
      _Page.others || _Page.saving || _Page.failed || _Page.saved => null,
    };
    if (step != null) {
      _count(step, OnboardingOutcome.back);
    }
  }

  void _back() {
    _countBack();
    setState(() => _page = _history.removeLast());
    _pageSeen();
  }

  void _useCloud() {
    _count(OnboardingStep.placeChoice, OnboardingOutcome.cloud);
    switch (_cloudBloc.tokenStatus) {
      case TokenStatus.confirmed:
        _saveInCloud();
      case TokenStatus.created || TokenStatus.none:
        _show(_Page.signIn);
    }
  }

  void _useOther() {
    _count(OnboardingStep.placeChoice, OnboardingOutcome.other);
    _show(_Page.others);
  }

  void _later() {
    _count(OnboardingStep.placeChoice, OnboardingOutcome.later);
    Navigator.of(context).pop();
  }

  /// Remembers that the link is for this vault, also after a restart.
  Future<void> _linkSent() async {
    final sentAt = _linkSentAt = _cloudBloc.tokenCreatedAt?.toUtc();
    try {
      await _kdbxBloc.appDataBloc.updateSetup(
        _vault.fileSource.uuid,
        (b) => b.cloudLinkSentAt = sentAt,
      );
    } catch (error, stackTrace) {
      // The email is on its way anyway.
      _logger.warning(
        'Unable to remember the link. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
    if (mounted) {
      // Another sign-in can be on the page by now, which goes on with the link.
      setState(() {});
    }
  }

  /// Leads back to the other places, if they were on a page before.
  void _giveUpSignIn() {
    if (_history.isEmpty) {
      Navigator.of(context).pop();
    } else {
      _back();
    }
  }

  KdbxOpenedFile get _vault => _kdbxBloc.fileForKdbxFile(_kdbxFile);

  /// With [nextTo], saves it next to these vaults. Asks again if there are
  /// others by now.
  Future<void> _saveInCloud({VaultsThere? nextTo}) {
    final cloud = _cloud!;
    return _saveWith(
      () => _saveIn(cloud, nextTo: nextTo),
      OnboardingOutcome.cloud,
    );
  }

  Future<VaultsThere?> _saveIn(
    AuthPassCloudProvider cloud, {
    required VaultsThere? nextTo,
  }) async {
    final signInMarker = _cloudBloc.signInMarker;
    final vaults = await cloud.listVaults();
    final name = CloudVault.nameOf(
      path.basename(_vault.fileSource.displayPath),
    );
    // While setting up, somebody may not know any more that there is one.
    final others = [
      for (final vault in vaults) ...[
        if (widget.progress.setup.isFirst || _isCalled(vault, name)) ...[
          vault,
        ],
      ],
    ];
    // Perhaps it already got a number, but AuthPass never heard about it.
    final numbered = RegExp(
      '^${RegExp.escape(name)} [0-9]+\$', // NON-NLS
      caseSensitive: false,
    );
    if (await _join(cloud, [
      ...others,
      for (final vault in vaults) ...[
        if (!others.contains(vault) &&
            numbered.hasMatch(CloudVault.nameOf(vault.name))) ...[
          vault,
        ],
      ],
    ])) {
      return null;
    }
    final newName = _freeName(name, vaults);
    if (others.any((vault) => !(nextTo?.has(vault) ?? false))) {
      return VaultsThere(
        email: await _loadEmail(),
        vaults: others,
        newName: newName == name ? null : newName,
        signInMarker: signInMarker,
      );
    }
    final databaseName = _kdbxFile.body.meta.databaseName;
    final renames = newName != name && databaseName.get() == name;
    if (renames) {
      databaseName.set(newName);
    }
    try {
      await _kdbxBloc.saveAsNewFile(
        _vault,
        CloudStorageSelectorSaveResult(
          null,
          newName + AppConstants.kdbxExtension,
        ),
        cloud,
      );
    } catch (_) {
      if (renames && databaseName.get() == newName) {
        databaseName.set(name);
      }
      rethrow;
    }
    return null;
  }

  static bool _isCalled(FileInfo vault, String name) =>
      CloudVault.nameOf(vault.name).toLowerCase() == name.toLowerCase();

  /// [name], or with a number if one of [vaults] has it.
  static String _freeName(String name, List<FileInfo> vaults) {
    var free = name;
    for (var i = 2; vaults.any((vault) => _isCalled(vault, free)); i++) {
      free = '$name $i'; // NON-NLS
    }
    return free;
  }

  /// Goes on with one of [vaults] if it is this vault. It can be there although
  /// AuthPass doesn't know, for example if the connection broke while saving.
  Future<bool> _join(
    AuthPassCloudProvider cloud,
    List<FileInfo> vaults,
  ) async {
    // Nobody saved this vault before there was one. The clocks can differ.
    final since = widget.progress.setup.createdAt.subtract(
      const Duration(days: 1),
    );
    final appData = await _kdbxBloc.appDataBloc.load();
    for (final other in vaults) {
      if (other.updatedAt.isAfter(since) &&
          await _kdbxBloc.joinIfSame(
                _vault,
                CloudVault(cloud, other, appData).source,
              ) !=
              null) {
        return true;
      }
    }
    return false;
  }

  /// Nothing else has to fail or wait for long because of it.
  Future<String?> _loadEmail() async {
    try {
      return await _cloudBloc.loadAccountEmail().timeout(
        const Duration(seconds: 5),
      );
    } catch (error) {
      // Without details, which can have the address.
      _logger.info('Unable to load the address. ${error.runtimeType}');
      return null;
    }
  }

  void _keepBoth() {
    _count(OnboardingStep.placeExists, OnboardingOutcome.cloud);
    _saveInCloud(nextTo: _saving!.there);
  }

  bool _isOpening = false;

  /// The new vault stays here, and nobody is asked about it any more.
  Future<void> _openThere(CloudVault vault) async {
    if (_isOpening) {
      // Tapped twice.
      return;
    }
    _isOpening = true;
    _count(OnboardingStep.placeExists, OnboardingOutcome.done);
    unawaited(_putOff());
    final navigator = Navigator.of(context);
    if (_kdbxBloc.fileForFileSource(vault.source) != null) {
      // The list has it already.
      navigator.pop();
      return;
    }
    await navigator.push(CredentialsScreen.route(vault.source));
    _isOpening = false;
  }

  Future<void> _putOff() async {
    try {
      await _kdbxBloc.appDataBloc.updateSetup(
        _vault.fileSource.uuid,
        (b) => b
          ..putOff.add(SetupTask.place.name)
          ..putOffAt = clock.now().toUtc(),
      );
    } catch (error, stackTrace) {
      _logger.warning(
        'Unable to put it off. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
  }

  Future<void> _saveInOther(StoragePlace place) async {
    final chosen = await chooseCloudPlace(context, _vault, place);
    if (chosen == null || !mounted) {
      return;
    }
    await _saveWith(() async {
      await _kdbxBloc.saveAsNewFile(
        _vault,
        chosen,
        chosen.provider ?? place.provider,
      );
      return null;
    }, OnboardingOutcome.other);
  }

  Future<void> _saveWith(
    Future<VaultsThere?> Function() save,
    OnboardingOutcome place,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final loc = AppLocalizations.of(context);
    if (_kdbxBloc.secondPlaceSaves[_kdbxFile] case final other?) {
      // Tapped twice, or started on another page.
      if (_saving != other) {
        _show(_Page.saving, canGoBack: false);
        await _follow(other);
      }
      return;
    }
    final saving = SecondPlaceSave(save: save, place: place);
    saving.outcome = _run(saving).then((outcome) => saving.result = outcome);
    _kdbxBloc.secondPlaceSaves[_kdbxFile] = saving;
    _show(_Page.saving, canGoBack: false);
    await _follow(saving);
    if (saving.pages == 0) {
      _tell(await saving.outcome, messenger, navigator, loc);
    }
  }

  /// Doesn't need this page any more.
  Future<SecondPlaceOutcome> _run(SecondPlaceSave saving) async {
    final FileSource before;
    try {
      before = _vault.fileSource;
      saving.there = await saving.save();
    } on CloudSignInRequiredException {
      // The server doesn't know this sign in any more.
      try {
        await _cloudBloc.clearToken();
      } catch (error) {
        _logger.warning('Unable to forget the sign-in. ${error.runtimeType}');
      }
      return SecondPlaceOutcome.signInRequired;
    } catch (error, stackTrace) {
      // Without details, which can have the account.
      _logger.warning(
        'Unable to save in a second place. ${error.runtimeType}',
        null,
        stackTrace,
      );
      _count(OnboardingStep.placeSaved, OnboardingOutcome.failed);
      return SecondPlaceOutcome.failed;
    }
    if (saving.there != null) {
      return SecondPlaceOutcome.asks;
    }
    _count(OnboardingStep.placeSaved, saving.place);
    saving.oldFile = await _ownFile(before);
    return SecondPlaceOutcome.saved;
  }

  /// Shows how [saving] ends.
  Future<void> _follow(SecondPlaceSave saving) async {
    if (!_isGone) {
      _saving?.pages--;
      saving.pages++;
    }
    _saving = saving;
    final outcome = await saving.outcome;
    if (_isGone || _saving != saving) {
      return;
    }
    _kdbxBloc.secondPlaceSaves[_kdbxFile] = null;
    switch (outcome) {
      case SecondPlaceOutcome.saved:
        _show(_Page.saved, canGoBack: false);
      case SecondPlaceOutcome.failed:
        _show(_Page.failed, canGoBack: false);
      case SecondPlaceOutcome.asks:
        _show(_Page.exists, canGoBack: false);
      case SecondPlaceOutcome.signInRequired:
        _show(_Page.signIn, canGoBack: false);
        setState(_addOffer);
    }
  }

  /// For whoever left the page. The button leads back to it.
  void _tell(
    SecondPlaceOutcome outcome,
    ScaffoldMessengerState? messenger,
    NavigatorState navigator,
    AppLocalizations loc,
  ) {
    bool isOpen() => _kdbxBloc.openedFilesKdbx.contains(_kdbxFile);
    if (!isOpen() || messenger == null || !messenger.mounted) {
      return;
    }
    final source = _vault.fileSource;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          switch (outcome) {
            SecondPlaceOutcome.saved => loc.placeSavedTitle(
              source.storageNameOnScreen(loc) ?? source.displayName,
            ),
            SecondPlaceOutcome.asks => loc.placeExistsMessage,
            SecondPlaceOutcome.failed ||
            SecondPlaceOutcome.signInRequired => loc.placeFailedMessage,
          },
        ),
        persist: false,
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: loc.placeShow,
          onPressed: () {
            // Not if a page has shown it meanwhile.
            if (navigator.mounted &&
                isOpen() &&
                _kdbxBloc.secondPlaceSaves[_kdbxFile] != null) {
              navigator.push(SecondPlaceScreen.route(widget.progress));
            }
          },
        ),
      ),
    );
  }

  Future<FileSourceLocal?> _ownFile(FileSource source) async {
    try {
      return source is FileSourceLocal &&
              path.basename(source.file.path) ==
                  widget.progress.setup.fileName &&
              await _kdbxBloc.isInOwnFolder(source)
          ? source
          : null;
    } on Exception catch (error, stackTrace) {
      // Without details, which can have the path.
      _logger.warning(
        'Unable to look for the old file. ${error.runtimeType}',
        null,
        stackTrace,
      );
      return null;
    }
  }

  Future<void> _deleteOldFile() => asyncRunTask((_) async {
    if (_wasOldFileDeleted) {
      // Tapped twice.
      return;
    }
    var wasDeleted = false;
    try {
      await _kdbxBloc.deleteMovedFile(_vault, _saving!.oldFile!);
      wasDeleted = true;
    } catch (error, stackTrace) {
      _logger.warning(
        'Unable to delete the old file. ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
    if (mounted) {
      setState(() {
        _wasOldFileDeleted = wasDeleted;
        _deletingFailed = !wasDeleted;
      });
    }
  });

  Future<void> _saveCopy() => asyncRunTask((_) async {
    final result = await saveVaultCopy(context, _vault);
    if (result != SaveCopyResult.saved) {
      return;
    }
    _count(OnboardingStep.placeSaved, OnboardingOutcome.copy);
    if (mounted) {
      Navigator.of(context).pop();
    }
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        // The first page can be one of these. "Later" also leaves the offer.
        if (didPop && _page != _Page.offer) {
          _countBack();
        }
        if (didPop) {
          _stopShowing();
        }
      },
      child: BackStep(
        enabled: _history.isNotEmpty,
        onBack: _back,
        child: switch (_page) {
          _Page.offer => _offer(loc),
          _Page.others => _others(loc),
          _Page.signIn => CloudSignIn(
            resumes:
                _isWaitingForLink(_linkSentAt) ||
                // From an earlier visit, whose email took until now.
                _isWaitingForLink(_progress?.setup.cloudLinkSentAt),
            keyParts: (_progress ?? widget.progress).keyParts,
            onStep: _countSignIn,
            onSent: _linkSent,
            onSignedIn: _saveInCloud,
            onClose: _giveUpSignIn,
          ),
          _Page.saving => _frame(
            title: loc.placeSaving,
            lead: loc.placeSavingLead,
            children: const [
              SizedBox(height: 24),
              Center(child: CircularProgressIndicator()),
            ],
          ),
          _Page.exists => _exists(loc),
          _Page.failed => _frame(
            title: loc.placeFailedTitle,
            lead: loc.placeFailedText,
            children: [
              const SizedBox(height: 8),
              SetupButton(
                label: loc.placeTryAgain,
                onPressed: () => _saveWith(_saving!.save, _saving!.place),
              ),
              const SizedBox(height: 8),
              SetupTextButton(
                label: loc.placeLater,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          _Page.saved => _savedPage(loc),
        },
      ),
    );
  }

  /// The progress as it is now.
  SetupProgress? get _progress {
    // It can be closed while this page goes away.
    final vault = context
        .watch<OpenedKdbxFiles>()
        .values
        .where((other) => other.kdbxFile == widget.progress.vault.kdbxFile)
        .firstOrNull;
    return vault == null
        ? null
        : SetupProgress.of(vault, context.watch<AppData>(), autofillOn: null);
  }

  Widget _frame({
    required String title,
    String? lead,
    required List<Widget> children,
  }) => SetupScaffold(
    // Starts at the top again.
    key: ValueKey(_page),
    keyParts: (_progress ?? widget.progress).keyParts,
    title: title,
    lead: lead,
    children: children,
  );

  Widget _offer(AppLocalizations loc) => _frame(
    title: loc.placeTitle(thisDevice),
    lead: loc.placeLead,
    children: [
      const SizedBox(height: 4),
      SetupHint(
        icon: AppIcons.lock,
        title: loc.placePrivateTitle,
        text: loc.placePrivateText(thisDevice),
      ),
      const SizedBox(height: 14),
      SetupHint(
        icon: AppIcons.email,
        title: loc.placeSignInTitle,
        text: loc.placeSignInText,
      ),
      if (!AuthPassPlatform.isWeb) ...[
        const SizedBox(height: 14),
        SetupHint(
          icon: AppIcons.cloudOff,
          title: loc.placeOfflineTitle,
          text: loc.placeOfflineText(thisDevice),
        ),
      ],
      const SizedBox(height: 24),
      SetupButton(label: loc.placeUseCloud, onPressed: _useCloud),
      const SizedBox(height: 8),
      SetupTextButton(label: loc.placeOther, onPressed: _useOther),
      SetupTextButton(label: loc.placeLater, onPressed: _later),
    ],
  );

  Widget _exists(AppLocalizations loc) {
    final there = _saving!.there!;
    final appData = context.watch<AppData>();
    final vaults = [
      for (final vault in there.vaults) ...[
        CloudVault(_cloud!, vault, appData),
      ],
    ];
    final single = vaults.length == 1 ? vaults.single : null;
    final hintStyle = Theme.of(context).textTheme.bodyMedium;
    return _frame(
      title: loc.placeExistsTitle(vaults.length),
      lead: switch (there.email) {
        final email? => loc.placeExistsLead(vaults.length, email),
        null => loc.placeExistsLeadUnknown(vaults.length),
      },
      children: [
        const SizedBox(height: 4),
        if (single != null) ...[
          SetupTile(
            leading: Icon(
              AppIcons.file,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(single.source.displayName),
            subtitle: single.changed(context),
            trailing: const SizedBox.shrink(),
            onTap: () => _openThere(single),
          ),
          const SizedBox(height: 16),
          SetupButton(
            label: loc.placeExistsOpen,
            onPressed: () => _openThere(single),
          ),
        ] else ...[
          for (final vault in vaults) ...[
            SetupChoice(
              icon: const Icon(AppIcons.file),
              title: vault.source.displayName,
              subtitle: vault.changed(context),
              onTap: () => _openThere(vault),
            ),
          ],
        ],
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.placeExistsKeep(vaults.length),
          onPressed: _keepBoth,
        ),
        const SizedBox(height: 16),
        Text(loc.placeExistsStays(thisDevice), style: hintStyle),
        if (there.newName case final newName?) ...[
          const SizedBox(height: 8),
          Text(
            loc.placeExistsNewName(vaults.length, newName),
            style: hintStyle,
          ),
        ],
      ],
    );
  }

  Widget _others(AppLocalizations loc) => _frame(
    title: loc.placeOther,
    lead: loc.placeOtherLead(thisDevice),
    children: [
      for (final place in StoragePlace.of(context)) ...[
        if (place.provider is! AuthPassCloudProvider) ...[
          SetupChoice(
            key: place.key,
            icon: place.provider.displayIcon.iconData.widget(),
            title: place.name(loc),
            subtitle: switch (place.provider) {
              WebDavProvider() when place.isKnownAccount => loc.openVaultWebDav,
              WebDavProvider() => loc.placeOtherWebDav,
              _ => place.detail ?? loc.placeOtherSignIn,
            },
            onTap: () => _saveInOther(place),
          ),
        ],
      ],
      SetupChoice(
        icon: const Icon(AppIcons.save),
        title: loc.placeCopy,
        subtitle: loc.placeCopyHint,
        // Another tap would open a second file picker after the first.
        onTap: task == null ? _saveCopy : () {},
      ),
    ],
  );

  Widget _savedPage(AppLocalizations loc) {
    final progress = _progress ?? widget.progress;
    final source = progress.vault.fileSource;
    final place = source.storageNameOnScreen(loc) ?? source.displayName;
    final isComplete = progress.keyParts.length == KeyPart.values.length;
    final howTo = progress.isInAuthPassCloud
        ? loc.placeSavedCloud(loc.setupOpen)
        : loc.placeSavedOther(loc.setupOpen);
    final theme = Theme.of(context);
    return _frame(
      title: isComplete ? loc.placeCompleteTitle : loc.placeSavedTitle(place),
      lead: isComplete ? loc.placeCompleteLead(place) : howTo,
      children: [
        if (isComplete) ...[
          Text(howTo, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
        ],
        if (_saving?.oldFile != null) ...[
          const SizedBox(height: 8),
          if (_wasOldFileDeleted) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                loc.placeOldRemoved,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ] else ...[
            SetupHint(
              icon: AppIcons.localFile,
              title: loc.placeOldTitle(thisDevice),
              text: loc.placeOldText,
            ),
            if (_deletingFailed) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  loc.placeOldFailed(place),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
            SetupTextButton(
              label: loc.placeOldRemove,
              onPressed: task == null ? _deleteOldFile : null,
            ),
          ],
        ],
        const SizedBox(height: 16),
        SetupButton(
          label: loc.placeDone,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
