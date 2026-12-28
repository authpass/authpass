import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/cloud/account_code_part.dart';
import 'package:authpass/ui/screens/cloud/cloud_deleted_account.dart';
import 'package:authpass/ui/screens/cloud/cloud_devices_question.dart';
import 'package:authpass/ui/screens/cloud/cloud_no_email.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/widgets/code_field.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/email_typo.dart';
import 'package:authpass/utils/platform.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:simple_form_field_validator/simple_form_field_validator.dart';

final _logger = Logger('cloud_sign_in');

enum _Page {
  email,
  link,
  tooMany,

  /// The account was deleted, and can still come back.
  deleted,

  /// Somebody is signed in, and other devices are, too.
  devices,
}

/// The pages for signing in to AuthPass Cloud: the address, and the code from
/// the email, whose link does the same. A server which doesn't know codes only
/// sends a link, and the page waits until it was opened. Fills the whole page.
class CloudSignIn extends StatefulWidget {
  const CloudSignIn({
    super.key,
    this.otherWay,
    required this.onSignedIn,
    required this.onClose,
    this.onSent,
    this.onStep,
    this.resumes = true,
    this.fillsIn = true,
    this.email,
    this.replaces = false,
    this.keyParts = KeyLogo.allParts,
  });

  /// What works without signing in, below the address.
  final Widget? otherWay;

  /// Called once, also if somebody signed in elsewhere meanwhile.
  final VoidCallback onSignedIn;

  /// Somebody gives up for now.
  final VoidCallback onClose;

  /// Called each time an email was sent.
  final Future<void> Function()? onSent;

  /// For counting the steps of the onboarding. Whoever is around this counts
  /// going back, from the last step with [OnboardingOutcome.seen].
  final void Function(OnboardingStep step, OnboardingOutcome outcome)? onStep;

  /// Whether it goes on with an email which was sent before. Otherwise that one
  /// can be for something else.
  final bool resumes;

  /// Whether it starts with the address from the last time.
  final bool fillsIn;

  /// What it starts with instead of the address from the last time.
  final String? email;

  /// Whether somebody is signed in, but wants to use another account. They stay
  /// signed in until the code or the link of the new one was used.
  final bool replaces;

  /// See [SetupScaffold.keyParts].
  final Set<KeyPart> keyParts;

  @override
  State<CloudSignIn> createState() => _CloudSignInState();
}

class _CloudSignInState extends State<CloudSignIn>
    with FutureTaskStateMixin, WidgetsBindingObserver {
  static const _checkInterval = Duration(seconds: 3);

  /// Email takes a moment. Offering this earlier makes people send several.
  static const _sendAgainAfter = Duration(seconds: 30);

  /// The link counts for that long.
  static const _linkWorks = Duration(hours: 1);

  /// A connection can die while AuthPass is in the background, and then never
  /// answers.
  static const _checkTimeout = Duration(seconds: 10);
  static const _codeTimeout = Duration(seconds: 30);

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  final _codeText = TextEditingController();
  final _codeFocus = FocusNode();

  late final Analytics _analytics;
  late final AuthPassCloudBloc _bloc;
  late _Page _page;

  Timer? _checkTimer;
  bool _isChecking = false;
  bool _isSignedIn = false;

  /// The sign-in which is there already, with [CloudSignIn.replaces].
  Object? _replaced;

  /// When the last link was sent, and where to. The address is not known any
  /// more after a restart.
  DateTime? _sentAt;
  String? _sentTo;
  bool _wasSentAgain = false;

  /// Whether the last email has another code than the one before.
  bool _isNewCode = false;

  /// What [_Page.link] waits for. Null if the server only sent a link.
  WaitingCloudCode? _code;

  /// Why the last code didn't sign in.
  Object? _codeError;

  /// Trying it again would only use up a try.
  String? _refusedCode;

  /// Whether a code is being checked.
  bool _isTrying = false;

  /// What [_Page.deleted] asks about.
  DeletedCloudAccount? _deleted;

  /// What [_Page.devices] asks about.
  CloudDevices? _devices;

  /// Whether they are being loaded.
  bool _isLooking = false;
  bool _isDone = false;

  /// From a link which was opened meanwhile.
  String? _nextCode;

  /// Why the last email was not sent.
  Object? _error;

  /// What somebody probably meant instead of the address in the field.
  String? _suggestion;

  /// Looks like a typo, but somebody said that it isn't one.
  String? _rightEmail;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _analytics = context.read<Analytics>();
    _bloc = context.read<AuthPassCloudBloc>();
    _bloc
      ..addListener(_tokenChanged)
      ..addLinkHandler(_takeLink);
    if (widget.replaces) {
      _replaced = _bloc.signInMarker;
    }
    final isWaiting =
        widget.resumes && _bloc.tokenStatus == TokenStatus.created;
    // The system can close AuthPass while somebody reads their email.
    _page = isWaiting && _resume() ? _Page.link : _Page.email;
    if (widget.fillsIn) {
      unawaited(_fillIn());
    }
    _pageSeen();
    // Not while the page is being created.
    if (_isConfirmed) {
      scheduleMicrotask(_signedIn);
    } else if (isWaiting && _page == _Page.email) {
      // The link has run out, but it can have been opened in time.
      scheduleMicrotask(_check);
    }
  }

  bool get _isConfirmed =>
      _bloc.tokenStatus == TokenStatus.confirmed &&
      (_replaced == null || !identical(_bloc.signInMarker, _replaced));

  /// Whoever was signed in before probably uses the same address again. It is
  /// selected, so that typing replaces it.
  Future<void> _fillIn() async {
    final email = widget.email ?? await _bloc.loadLastEmail();
    if (mounted && email != null && _email.text.isEmpty) {
      _email.value = TextEditingValue(
        text: email,
        selection: TextSelection(baseOffset: 0, extentOffset: email.length),
      );
    }
  }

  @override
  void didUpdateWidget(CloudSignIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Somebody went back while the email was being sent, and is here again.
    if (widget.resumes &&
        !oldWidget.resumes &&
        task == null &&
        _page == _Page.email &&
        _bloc.tokenStatus == TokenStatus.created &&
        _resume()) {
      _suggestion = null;
      _page = _Page.link;
      _pageSeen();
    }
  }

  /// Returns whether the email which was sent before still counts.
  bool _resume() {
    final code = _bloc.waitingCode;
    final sentAt = _bloc.tokenCreatedAt;
    if (sentAt == null ||
        (code?.hasRunOut ?? clock.now().difference(sentAt) >= _linkWorks)) {
      return false;
    }
    _code = code;
    _codeError = null;
    _codeText.clear();
    _sentAt = sentAt;
    _sentTo = _bloc.pendingEmail;
    // For "Another address", which can be a small change.
    _email.text = _sentTo ?? ''; // NON-NLS
    return true;
  }

  @override
  void dispose() {
    _bloc
      ..removeListener(_tokenChanged)
      ..removeLinkHandler(_takeLink);
    WidgetsBinding.instance.removeObserver(this);
    _checkTimer?.cancel();
    // Whoever counts the steps also counts going back, and can come back here.
    if (_page == _Page.link && !_isSignedIn && widget.onStep == null) {
      _analytics.events.trackCloudAuth(CloudAuthAction.authCanceled);
    }
    _email.dispose();
    _emailFocus.dispose();
    _codeText.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _page == _Page.link) {
      // Somebody probably comes back from opening the link.
      _check();
    }
  }

  void _tokenChanged() {
    if (_isConfirmed) {
      _signedIn();
    } else if (mounted && _page == _Page.link) {
      if (_code case final code?) {
        // Without a new one, somebody gave it up elsewhere.
        setState(() => _code = _bloc.waitingCode ?? code.ended());
      }
    }
  }

  /// The link of the email was opened on this device.
  bool _takeLink(CloudSignInLink link) {
    if (!mounted || _page != _Page.link || link.id != _code?.linkId) {
      return false;
    }
    if (_isTrying) {
      _nextCode = link.code;
    } else {
      _codeText.text = link.code;
      _tryCode();
    }
    return true;
  }

  /// Without a tap, as soon as the last digit is there.
  void _codeChanged(String code) {
    if (_codeError != null) {
      setState(() => _codeError = null);
    }
    if (code.length == _code?.length) {
      _tryCode();
    }
  }

  Future<void> _tryCode() async {
    final code = _codeText.text;
    if (_isTrying ||
        _isSignedIn ||
        code.length != _code?.length ||
        code == _refusedCode) {
      return;
    }
    setState(() {
      _isTrying = true;
      _codeError = null;
    });
    final linkId = _code?.linkId;
    Object? failure;
    DeletedCloudAccount? deleted;
    try {
      // After that this page closes, see [_tokenChanged].
      deleted = await _bloc.signInWithCode(code).timeout(_codeTimeout);
    } catch (error) {
      // Without details, which can have the code.
      _logger.info('Unable to use the code. ${error.runtimeType}');
      failure = error;
    }
    if (!mounted) {
      return;
    }
    final next = _nextCode;
    _nextCode = null;
    if (deleted != null) {
      _isTrying = false;
      _deleted = deleted;
      _show(_Page.deleted);
      return;
    }
    if (_code?.linkId != linkId) {
      // Somebody chose another address meanwhile.
      setState(() => _isTrying = false);
      return;
    }
    setState(() {
      _isTrying = false;
      _codeError = failure;
      if (failure is CloudCodeRefusedException) {
        _refusedCode = code;
        if (failure.reason != CloudCodeRefusal.wrong) {
          _code = _code?.ended();
        }
      } else {
        _refusedCode = null;
      }
    });
    if (failure == null || _isSignedIn) {
      return;
    }
    if (next != null && !(_code?.hasRunOut ?? true)) {
      _codeText.text = next;
      await _tryCode();
    } else {
      widget.onStep?.call(OnboardingStep.cloudLink, OnboardingOutcome.failed);
      // Typing starts again.
      _codeText.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _codeText.text.length,
      );
      _codeFocus.requestFocus();
    }
  }

  void _signedIn() {
    if (!mounted || _isSignedIn) {
      return;
    }
    _isSignedIn = true;
    _checkTimer?.cancel();
    final hasCode = _page == _Page.link || _page == _Page.deleted;
    if (hasCode || _isChecking) {
      _analytics.events.trackCloudAuth(CloudAuthAction.authSuccess);
    }
    if (hasCode) {
      widget.onStep?.call(OnboardingStep.cloudLink, OnboardingOutcome.done);
    }
    // Taking back an account leaves no other device signed in.
    if (_page == _Page.link && _code != null) {
      unawaited(_lookAtDevices());
    } else {
      _done();
    }
  }

  /// Only once, as somebody can go back while the devices are loading.
  void _done() {
    if (!_isDone) {
      _isDone = true;
      widget.onSignedIn();
    }
  }

  Future<void> _lookAtDevices() async {
    setState(() => _isLooking = true);
    final devices = await CloudDevicesQuestion.load(context);
    if (!mounted || _isDone) {
      return;
    }
    if (devices == null) {
      _done();
    } else {
      _devices = devices;
      _show(_Page.devices);
    }
  }

  void _pageSeen() {
    _checkTimer?.cancel();
    switch (_page) {
      case _Page.link:
        widget.onStep?.call(OnboardingStep.cloudLink, OnboardingOutcome.seen);
        _startChecking();
      case _Page.email:
        widget.onStep?.call(OnboardingStep.cloudEmail, OnboardingOutcome.seen);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _emailFocus.requestFocus();
          }
        });
      case _Page.tooMany:
      case _Page.deleted:
      case _Page.devices:
        break;
    }
  }

  void _startChecking() {
    _checkTimer?.cancel();
    _checkTimer = Timer.periodic(_checkInterval, (_) => _check());
    scheduleMicrotask(_check);
  }

  void _show(_Page page) {
    setState(() => _page = page);
    _pageSeen();
  }

  bool _isSentSince(Duration duration) => switch (_sentAt) {
    final sentAt? => clock.now().difference(sentAt) >= duration,
    null => false,
  };

  bool get _hasRunOut => _code?.hasRunOut ?? _isSentSince(_linkWorks);

  Future<void> _check() async {
    if (!mounted || _isChecking || _isSignedIn) {
      return;
    }
    if (_page == _Page.link && _code != null) {
      // Only somebody here can use the code. But it can have run out.
      setState(() {});
      return;
    }
    // Checks once more after that, for a link which was opened just in time.
    final isLast = _page == _Page.link && _hasRunOut;
    _isChecking = true;
    try {
      final isConfirmed = await _bloc.checkConfirmed().timeout(_checkTimeout);
      if (isConfirmed && (_replaced == null || _isConfirmed)) {
        _signedIn();
      } else if (isLast) {
        _checkTimer?.cancel();
      }
    } catch (error) {
      // Offline, for example. The next time can work.
      _logger.fine('Unable to check for the link. ${error.runtimeType}');
    } finally {
      _isChecking = false;
    }
    if (mounted && _page == _Page.link) {
      // Sending it again can be possible by now.
      setState(() {});
    }
  }

  /// Returns whether the email was sent. Otherwise [_error] says why not.
  Future<bool> _send(String email) async {
    final linkId = _code?.linkId;
    try {
      await _bloc.authenticate(email);
      _analytics.events.trackCloudAuth(CloudAuthAction.authSend);
      _error = null;
      _codeError = null;
      _refusedCode = null;
      if (mounted) {
        _codeText.clear();
      }
      _code = _bloc.waitingCode;
      _isNewCode = _code?.linkId != linkId;
      _sentAt = clock.now();
      _sentTo = email;
      await widget.onSent?.call();
      return true;
    } catch (error, stackTrace) {
      // Without details, which can have the address.
      _logger.warning(
        'Unable to send the email. ${error.runtimeType}',
        null,
        stackTrace,
      );
      _error = error;
      return false;
    }
  }

  void _submit() {
    // Enter also works while it is being sent, or while there is a question.
    if (task != null ||
        _suggestion != null ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final email = _email.text.trim();
    final suggestion = emailWithoutTypo(email);
    if (suggestion != null && email != _rightEmail) {
      setState(() => _suggestion = suggestion);
      return;
    }
    _sendFirst();
  }

  void _answerSuggestion({required bool take}) {
    if (take) {
      _email.text = _suggestion!;
    } else {
      _rightEmail = _email.text.trim();
    }
    setState(() => _suggestion = null);
    _sendFirst();
  }

  Future<void> _sendFirst() => asyncRunTask((_) async {
    final wasSent = await _send(_email.text.trim());
    widget.onStep?.call(
      OnboardingStep.cloudEmail,
      wasSent ? OnboardingOutcome.done : OnboardingOutcome.failed,
    );
    if (!mounted || _isSignedIn) {
      return;
    }
    if (wasSent) {
      _wasSentAgain = false;
      _show(_Page.link);
    } else if (_tooMany != null) {
      _show(_Page.tooMany);
    } else {
      setState(() {});
    }
  });

  Future<void> _sendAgain() => asyncRunTask((_) async {
    _analytics.events.trackCloudAuth(CloudAuthAction.authResend);
    final wasSent = await _send(_sentTo!);
    if (!mounted || _isSignedIn) {
      return;
    }
    setState(() => _wasSentAgain = wasSent);
    // The last link can have run out.
    _startChecking();
  });

  Future<void> _useOtherAddress() => asyncRunTask((_) async {
    if (_page == _Page.link) {
      widget.onStep?.call(OnboardingStep.cloudLink, OnboardingOutcome.changed);
    }
    try {
      await _bloc.cancelSignIn();
    } catch (error) {
      // The next link replaces it anyway.
      _logger.warning('Unable to forget the email. ${error.runtimeType}');
    }
    if (mounted) {
      _error = null;
      _code = null;
      _show(_Page.email);
    }
  });

  EmailRefusedException? get _tooMany => switch (_error) {
    final EmailRefusedException error
        when error.reason == EmailRefusal.tooMany =>
      error,
    _ => null,
  };

  /// Why no email went out.
  String? get _problem => switch (_error) {
    final error? => emailProblem(context, error),
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return switch (_page) {
      _Page.email => _emailPage(loc),
      _Page.link => switch (_code) {
        final code? => PopScope(
          // Somebody is signed in by then, which has to be told.
          canPop: !_isLooking,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _isLooking) {
              _done();
            }
          },
          child: _codePage(loc, code),
        ),
        null => _linkPage(loc),
      },
      _Page.tooMany => _tooManyPage(loc),
      _Page.deleted => CloudDeletedAccount(
        account: _deleted!,
        onStartAgain: _useOtherAddress,
        onClose: widget.onClose,
      ),
      _Page.devices => CloudDevicesQuestion(
        devices: _devices!,
        onDone: _done,
      ),
    };
  }

  Widget _frame({
    required String title,
    String? lead,
    required List<Widget> children,
  }) => SetupScaffold(
    // Starts at the top again.
    key: ValueKey(_page),
    keyParts: widget.keyParts,
    title: title,
    lead: lead,
    children: children,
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
            errorText: _problem,
            errorMaxLines: 5,
          ),
          // It has to stay the address which the email goes to.
          readOnly: task != null,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) {
            if (_error != null || _suggestion != null) {
              setState(() {
                _error = null;
                _suggestion = null;
              });
            }
          },
          onFieldSubmitted: (_) => _submit(),
          validator: (value) =>
              (SValidator.notEmpty(msg: loc.authPassCloudAuthEmailInvalid) +
                      SValidator.email(msg: loc.authPassCloudAuthEmailInvalid))
                  .call(value?.trim()),
        ),
      ),
      const SizedBox(height: 20),
      if (_suggestion case final suggestion?) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            loc.cloudEmailSuggest(suggestion),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 16),
        SetupButton(
          label: loc.cloudEmailSuggestYes,
          onPressed: () => _answerSuggestion(take: true),
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.cloudEmailSuggestNo,
          onPressed: () => _answerSuggestion(take: false),
        ),
      ] else ...[
        SetupButton(
          label: loc.cloudEmailSend,
          busy: task != null,
          onPressed: _submit,
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.cloudEmailAbout,
          onPressed: () =>
              DialogUtils.openUrl(AppConstants.authPassCloudInfoUrl),
        ),
        SetupTextButton(
          label: loc.cloudEmailPrivacy,
          onPressed: () =>
              DialogUtils.openUrl(AppConstants.authPassCloudPrivacyUrl),
        ),
        ?widget.otherWay,
      ],
    ],
  );

  String? _codeProblem(AppLocalizations loc, WaitingCloudCode code) {
    final error = _codeError;
    if (error is CloudCodeRefusedException) {
      return switch (error.reason) {
        CloudCodeRefusal.wrong => loc.cloudCodeWrong(error.triesLeft),
        CloudCodeRefusal.expired => loc.cloudCodeRanOut,
        CloudCodeRefusal.ended => loc.cloudCodeEnded,
      };
    }
    return code.hasRunOut
        ? loc.cloudCodeRanOut
        : error == null
        ? null
        : loc.cloudCodeFailed;
  }

  Widget _codePage(AppLocalizations loc, WaitingCloudCode code) {
    final theme = Theme.of(context);
    final email = _sentTo;
    final isLate = _isSentSince(_sendAgainAfter);
    final hasRunOut = code.hasRunOut;
    final isBusy = task != null || _isTrying || _isLooking;
    final codeProblem = _codeProblem(loc, code);
    final sendProblem = _problem;
    final hint =
        sendProblem ??
        (hasRunOut
            ? null
            : _wasSentAgain
            ? (_isNewCode ? loc.cloudCodeSentNew : loc.cloudCodeSentAgain)
            // Whoever typed a code has the email.
            : isLate && codeProblem == null
            ? loc.cloudCodeNothing
            : null);
    final sendAgain = email == null || isBusy ? null : _sendAgain;
    // Links only open AuthPass on some systems.
    final device = AuthPassPlatform.isWeb
        ? 'other' // NON-NLS
        : AuthPassPlatform.isMacOS
        ? 'mac' // NON-NLS
        : thisDevice;
    return _frame(
      title: loc.cloudCodeTitle,
      lead: [
        if (email != null) ...[
          loc.cloudCodeLead(email),
        ] else ...[
          loc.cloudCodeLeadUnknown,
        ],
        if (!hasRunOut) ...[loc.cloudCodeHow(device)],
      ].join(CharConstants.space),
      children: [
        const SizedBox(height: 8),
        if (!hasRunOut) ...[
          CodeField(
            controller: _codeText,
            focusNode: _codeFocus,
            length: code.length,
            label: loc.cloudCodeLabel,
            hasError: _codeError is CloudCodeRefusedException,
            readOnly: isBusy,
            onChanged: _codeChanged,
            onSubmitted: _tryCode,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 4,
            child: _isTrying || _isLooking
                ? LinearProgressIndicator(semanticsLabel: loc.cloudLinkWorking)
                : null,
          ),
          const SizedBox(height: 8),
        ],
        if (codeProblem != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              codeProblem,
              style: hasRunOut
                  ? theme.textTheme.bodyLarge
                  : theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (hint != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              hint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: sendProblem == null ? null : theme.colorScheme.error,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (hasRunOut && email != null) ...[
          SetupButton(
            label: loc.cloudLinkNewEmail,
            busy: task != null,
            onPressed: sendAgain,
          ),
          const SizedBox(height: 8),
        ] else ...[
          if (_codeError != null &&
              _codeError is! CloudCodeRefusedException) ...[
            // Nothing is wrong with the code, so it doesn't have to be typed
            // again.
            SetupTextButton(
              label: loc.placeTryAgain,
              onPressed: isBusy ? null : _tryCode,
            ),
          ],
          if (isLate && email != null) ...[
            SetupTextButton(label: loc.cloudLinkAgain, onPressed: sendAgain),
          ],
        ],
        SetupTextButton(
          label: loc.cloudLinkOther,
          onPressed: isBusy ? null : _useOtherAddress,
        ),
        SetupTextButton(
          label: loc.cloudCodeNoEmail,
          onPressed: () =>
              Navigator.of(context).push(CloudNoEmailScreen.route()),
        ),
      ],
    );
  }

  Widget _linkPage(AppLocalizations loc) {
    final theme = Theme.of(context);
    final email = _sentTo;
    final isLate = _isSentSince(_sendAgainAfter);
    final hasRunOut = _hasRunOut;
    final problem = _problem;
    return _frame(
      title: loc.cloudLinkTitle,
      lead: email == null ? loc.cloudLinkLeadAgain : loc.cloudLinkLead(email),
      children: [
        const SizedBox(height: 8),
        if (hasRunOut) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              loc.cloudLinkRanOut,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ] else ...[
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
        ],
        const SizedBox(height: 24),
        if (problem != null || (!hasRunOut && (_wasSentAgain || isLate))) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              problem ??
                  (_wasSentAgain ? loc.cloudLinkSentAgain : loc.cloudLinkSpam),
              style: problem != null
                  ? theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    )
                  : theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (isLate && email != null) ...[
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

  Widget _tooManyPage(AppLocalizations loc) {
    final theme = Theme.of(context);
    return _frame(
      title: loc.cloudTooManyTitle,
      lead: loc.cloudTooManyLead,
      children: [
        Text(
          [
            tryEmailAgain(context, _tooMany?.nextAt),
            CharConstants.space,
            loc.cloudTooManyLogins(thisDevice),
          ].join(),
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        SetupButton(
          label: MaterialLocalizations.of(context).okButtonLabel,
          onPressed: widget.onClose,
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.cloudLinkOther,
          onPressed: task == null ? _useOtherAddress : null,
        ),
      ],
    );
  }
}
