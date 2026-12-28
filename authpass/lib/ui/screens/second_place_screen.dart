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
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/ui/widgets/savefile/save_file.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart' show KdbxFile;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

final _logger = Logger('second_place_screen');

enum _Page { offer, others, signIn, saving, failed, saved }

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

  Future<void> _saveInCloud() {
    final cloud = _cloud!;
    return _saveWith(() async {
      final name = path.basename(_vault.fileSource.displayPath);
      await _kdbxBloc.saveAsNewFile(
        _vault,
        CloudStorageSelectorSaveResult(
          null,
          name.toLowerCase().endsWith(AppConstants.kdbxExtension)
              ? name
              : name + AppConstants.kdbxExtension,
        ),
        cloud,
      );
    }, OnboardingOutcome.cloud);
  }

  Future<void> _saveInOther(CloudStorageProvider provider) async {
    final chosen = await chooseCloudPlace(context, _vault, provider);
    if (chosen == null || !mounted) {
      return;
    }
    await _saveWith(
      () => _kdbxBloc.saveAsNewFile(_vault, chosen, provider),
      OnboardingOutcome.other,
    );
  }

  Future<void> _saveWith(
    Future<void> Function() save,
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
      await saving.save();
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
          outcome == SecondPlaceOutcome.saved
              ? loc.placeSavedTitle(
                  source.storageName(loc) ?? source.displayName,
                )
              : loc.placeFailedMessage,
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

  Widget _others(AppLocalizations loc) => _frame(
    title: loc.placeOther,
    lead: loc.placeOtherLead(thisDevice),
    children: [
      for (final provider in _providers) ...[
        if (provider is! AuthPassCloudProvider) ...[
          SetupChoice(
            icon: provider.displayIcon.iconData.widget(),
            title: provider.displayName,
            subtitle: provider is WebDavProvider
                ? loc.placeOtherWebDav
                : loc.placeOtherSignIn,
            onTap: () => _saveInOther(provider),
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
    final place = source.storageName(loc) ?? source.displayName;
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
