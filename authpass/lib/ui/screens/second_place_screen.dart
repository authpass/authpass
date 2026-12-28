import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/savefile/save_database_copy.dart';
import 'package:authpass/ui/widgets/savefile/save_file.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/ui/widgets/utils/back_step.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:simple_form_field_validator/simple_form_field_validator.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('second_place_screen');

enum _Page { offer, others, email, link, saving, failed, saved }

/// What somebody chose before [SecondPlaceScreen] opened.
enum SecondPlaceStart {
  /// Nothing yet, so it offers AuthPass Cloud.
  offer,
  cloud,
  others,
}

/// For texts with "this phone" or "this computer".
@NonNls
String get thisDevice =>
    AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS ? 'phone' : 'other';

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
    with FutureTaskStateMixin, WidgetsBindingObserver {
  static const _checkInterval = Duration(seconds: 3);

  /// Email takes a moment. Offering this earlier makes people send several.
  static const _sendAgainAfter = Duration(seconds: 30);

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _emailFocus = FocusNode();

  // Saving can end after somebody left the page.
  late final Analytics _analytics;
  late final KdbxBloc _kdbxBloc;
  late final AuthPassCloudBloc _cloudBloc;

  /// The pages before [_page], to go back to.
  final _history = <_Page>[];
  late _Page _page;

  Timer? _checkTimer;
  bool _isChecking = false;
  DateTime? _sentAt;

  /// See [VaultSetup.cloudLinkSentAt].
  DateTime? _linkSentAt;
  bool _wasSentAgain = false;
  bool _sendingFailed = false;

  /// What saves the vault, to try it again.
  Future<void> Function()? _save;

  /// The file from which the vault moved away, while it is still there.
  FileSourceLocal? _oldFile;
  bool _wasOldFileDeleted = false;
  bool _deletingFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _analytics = context.read<Analytics>();
    _kdbxBloc = context.read<KdbxBloc>();
    _cloudBloc = context.read<AuthPassCloudBloc>();
    _linkSentAt = widget.progress.setup.cloudLinkSentAt;
    _page = _firstPage();
    _pageSeen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _checkTimer?.cancel();
    _email.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _page == _Page.link) {
      // Somebody probably comes back from opening the link.
      _check();
    }
  }

  AuthPassCloudProvider? get _cloud =>
      _cloudBloc.featureFlags.authpassCloud ?? false
      ? _providers.whereType<AuthPassCloudProvider>().firstOrNull
      : null;

  Set<CloudStorageProvider> get _providers =>
      context.read<CloudStorageBloc>().availableCloudStorage;

  /// The system can close AuthPass while somebody reads their email.
  _Page _firstPage() {
    if (_cloud == null || widget.start == SecondPlaceStart.others) {
      return _Page.others;
    }
    if (_isWaitingForLink) {
      _sentAt = _linkSentAt;
      return _Page.link;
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
    return _Page.email;
  }

  /// Whether the last link was sent here and for this vault, and not long ago.
  /// Opening one for the mail, for example, must not move the vault.
  bool get _isWaitingForLink {
    final sentAt = _linkSentAt;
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

  static OnboardingStep? _stepOf(_Page page) => switch (page) {
    _Page.offer => OnboardingStep.placeChoice,
    _Page.email => OnboardingStep.cloudEmail,
    _Page.link => OnboardingStep.cloudLink,
    _Page.others || _Page.saving || _Page.failed || _Page.saved => null,
  };

  void _pageSeen() {
    if (_stepOf(_page) case final step?) {
      _count(step, OnboardingOutcome.seen);
    }
    _checkTimer?.cancel();
    if (_page == _Page.link) {
      _checkTimer = Timer.periodic(_checkInterval, (_) => _check());
      scheduleMicrotask(_check);
    }
    if (_page == _Page.email) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _emailFocus.requestFocus();
        }
      });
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
    if (_stepOf(_page) case final step?) {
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
        // Somebody can have gone back while waiting.
        _show(_isWaitingForLink ? _Page.link : _Page.email);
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

  Future<bool> _sendLink() async {
    try {
      await _cloudBloc.authenticate(_email.text.trim());
      final sentAt = _linkSentAt = _cloudBloc.tokenCreatedAt?.toUtc();
      await _kdbxBloc.appDataBloc.updateSetup(
        _vault.fileSource.uuid,
        (b) => b.cloudLinkSentAt = sentAt,
      );
      _analytics.events.trackCloudAuth(CloudAuthAction.authSend);
      return true;
    } catch (error, stackTrace) {
      // Without details, which can have the address.
      _logger.warning(
        'Unable to send the link. ${error.runtimeType}',
        null,
        stackTrace,
      );
      return false;
    }
  }

  Future<void> _submitEmail() async {
    // Enter also works while it is being sent.
    if (task != null || !_formKey.currentState!.validate()) {
      return;
    }
    await asyncRunTask((_) async {
      final wasSent = await _sendLink();
      _count(
        OnboardingStep.cloudEmail,
        wasSent ? OnboardingOutcome.done : OnboardingOutcome.failed,
      );
      if (!mounted || _page != _Page.email) {
        return;
      }
      setState(() => _sendingFailed = !wasSent);
      if (wasSent) {
        _sentAt = clock.now();
        _wasSentAgain = false;
        _show(_Page.link);
      }
    });
  }

  Future<void> _sendAgain() => asyncRunTask((_) async {
    _analytics.events.trackCloudAuth(CloudAuthAction.authResend);
    final wasSent = await _sendLink();
    if (!mounted) {
      return;
    }
    setState(() {
      _sendingFailed = !wasSent;
      if (wasSent) {
        _sentAt = clock.now();
        _wasSentAgain = true;
      }
    });
  });

  void _useOtherAddress() {
    _count(OnboardingStep.cloudLink, OnboardingOutcome.changed);
    setState(() {
      _history.clear();
      if (widget.start == SecondPlaceStart.offer) {
        _history.add(_Page.offer);
      }
      _sendingFailed = false;
      _page = _Page.email;
    });
    _pageSeen();
  }

  Future<void> _check() async {
    if (_isChecking) {
      return;
    }
    _isChecking = true;
    var isConfirmed = false;
    try {
      isConfirmed =
          _cloudBloc.tokenStatus == TokenStatus.confirmed ||
          await _cloudBloc.checkConfirmed();
    } catch (error) {
      // Offline, for example. The next time can work.
      _logger.fine('Unable to check for the link. ${error.runtimeType}');
    } finally {
      _isChecking = false;
    }
    if (!mounted || _page != _Page.link) {
      return;
    }
    if (isConfirmed) {
      _analytics.events.trackCloudAuth(CloudAuthAction.authSuccess);
      _count(OnboardingStep.cloudLink, OnboardingOutcome.done);
      await _saveInCloud();
    } else {
      // Sending it again can be possible by now.
      setState(() {});
    }
  }

  KdbxOpenedFile get _vault =>
      _kdbxBloc.fileForKdbxFile(widget.progress.vault.kdbxFile);

  Future<void> _saveInCloud() => _saveWith(() async {
    final cloud = _cloud!;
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
    OnboardingOutcome outcome,
  ) async {
    _save = () => _saveWith(save, outcome);
    _show(_Page.saving, canGoBack: false);
    final before = _vault.fileSource;
    try {
      await save();
    } on CloudSignInRequiredException {
      // The server doesn't know this sign in any more.
      await _cloudBloc.clearToken();
      if (mounted) {
        _show(_Page.email, canGoBack: false);
      }
      return;
    } catch (error, stackTrace) {
      // Without details, which can have the account.
      _logger.warning(
        'Unable to save in a second place. ${error.runtimeType}',
        null,
        stackTrace,
      );
      _count(OnboardingStep.placeSaved, OnboardingOutcome.failed);
      if (mounted) {
        _show(_Page.failed, canGoBack: false);
      }
      return;
    }
    _count(OnboardingStep.placeSaved, outcome);
    final oldFile = await _ownFile(before);
    if (mounted) {
      _oldFile = oldFile;
      _show(_Page.saved, canGoBack: false);
    }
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
      await _kdbxBloc.deleteMovedFile(_vault, _oldFile!);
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
      },
      child: BackStep(
        enabled: _history.isNotEmpty,
        onBack: _back,
        child: switch (_page) {
          _Page.offer => _offer(loc),
          _Page.others => _others(loc),
          _Page.email => _emailPage(loc),
          _Page.link => _linkPage(loc),
          _Page.saving => _frame(
            title: loc.placeSaving,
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
                onPressed: () => _save?.call(),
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

  Widget _emailPage(AppLocalizations loc) => _frame(
    title: loc.cloudEmailTitle,
    lead: loc.cloudEmailLead,
    children: [
      Form(
        key: _formKey,
        child: TextFormField(
          controller: _email,
          focusNode: _emailFocus,
          decoration: InputDecoration(
            labelText: loc.cloudEmailLabel,
            errorText: _sendingFailed ? loc.cloudEmailFailed : null,
            errorMaxLines: 3,
          ),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) {
            if (_sendingFailed) {
              setState(() => _sendingFailed = false);
            }
          },
          onFieldSubmitted: (_) => _submitEmail(),
          validator: (value) =>
              (SValidator.notEmpty(msg: loc.authPassCloudAuthEmailInvalid) +
                      SValidator.email(msg: loc.authPassCloudAuthEmailInvalid))
                  .call(value?.trim()),
        ),
      ),
      const SizedBox(height: 20),
      SetupButton(
        label: loc.cloudEmailSend,
        busy: task != null,
        onPressed: _submitEmail,
      ),
    ],
  );

  Widget _linkPage(AppLocalizations loc) {
    final theme = Theme.of(context);
    // Not known any more after a restart.
    final email = _email.text.trim();
    final sentAt = _sentAt;
    final isLate =
        sentAt != null && clock.now().difference(sentAt) >= _sendAgainAfter;
    return _frame(
      title: loc.cloudLinkTitle,
      lead: email.isEmpty ? loc.cloudLinkLeadAgain : loc.cloudLinkLead(email),
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                loc.cloudLinkWaiting,
                style: theme.textTheme.bodyLarge,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (_sendingFailed || _wasSentAgain || isLate) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              _sendingFailed
                  ? loc.cloudEmailFailed
                  : _wasSentAgain
                  ? loc.cloudLinkSentAgain
                  : loc.cloudLinkSpam,
              style: _sendingFailed
                  ? theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    )
                  : theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (isLate && email.isNotEmpty) ...[
          SetupTextButton(
            label: loc.cloudLinkAgain,
            onPressed: task == null ? _sendAgain : null,
          ),
        ],
        SetupTextButton(
          label: loc.cloudLinkOther,
          onPressed: task == null ? _useOtherAddress : null,
        ),
      ],
    );
  }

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
        if (_oldFile != null) ...[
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
