import 'dart:async';

import 'package:authpass/autofill/autofill_switch.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/browser/settings.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/second_place_screen.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/login_site.dart';
import 'package:authpass/utils/platform.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('autofill_setup_screen');

/// Leads to turning AutoFill on, which happens outside of AuthPass, and then
/// to trying it with a login of the vault.
class AutofillSetupScreen extends StatefulWidget {
  const AutofillSetupScreen({
    super.key,
    required this.progress,
    this.entry,
    this.isOn = false,
    this.askBrowsers,
  });

  static Route<void> route(
    SetupProgress progress, {
    KdbxEntry? entry,
    bool isOn = false,
  }) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/autofillSetup'),
    builder: (_) =>
        AutofillSetupScreen(progress: progress, entry: entry, isOn: isOn),
  );

  final SetupProgress progress;

  /// The login to try. Without it, one of the vault.
  final KdbxEntry? entry;

  /// Whether AutoFill is on already.
  final bool isOn;

  /// Asks the browsers on an Android phone, unless a test does it.
  @visibleForTesting
  final Future<List<BrowserAutofillStatus>> Function()? askBrowsers;

  @override
  State<AutofillSetupScreen> createState() => _AutofillSetupScreenState();
}

class _AutofillSetupScreenState extends State<AutofillSetupScreen>
    with FutureTaskStateMixin, WidgetsBindingObserver {
  late bool _isOn = widget.isOn;

  /// Browsers which fill in by themselves until somebody tells them not to.
  List<BrowserAutofillStatus> _browsers = const [];
  bool _wasSiteOpened = false;
  int _questions = 0;

  late final (String name, String url)? _site = _findSite();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _seen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A browser can have been connected.
    unawaited(_check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Somebody probably comes back from the settings.
      unawaited(_check());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  OnboardingStep get _step =>
      _isOn ? OnboardingStep.tryFilling : OnboardingStep.autofillSetup;

  void _count(OnboardingOutcome outcome) => context
      .read<Analytics>()
      .countOnboarding(widget.progress, _step, outcome);

  void _seen() => _count(OnboardingOutcome.seen);

  (String, String)? _findSite() {
    final entries = [
      ?widget.entry,
      ...const AllEntries().entries([widget.progress.vault.kdbxFile]),
    ];
    for (final entry in entries) {
      final url = entry.getString(KdbxKeyCommon.URL)?.getText()?.trim();
      final address = url == null ? null : LoginSite.webAddress(url);
      if (address != null &&
          CredentialMatcher.instance.registrableDomain(url) != null) {
        final name = entry.label;
        return (
          name == null || name.isEmpty ? CredentialMatcher.hostOf(url)! : name,
          address,
        );
      }
    }
    return null;
  }

  Future<void> _check() async {
    final question = ++_questions;
    final isOn = await AutofillSwitch.isOnHere(context) ?? false;
    var browsers = const <BrowserAutofillStatus>[];
    final askBrowsers =
        widget.askBrowsers ??
        (AuthPassPlatform.isAndroid
            ? AutofillService().getBrowserAutofillStatus
            : null);
    if ((isOn || _isOn) && askBrowsers != null) {
      try {
        browsers = [
          ...(await askBrowsers()).where(
            (browser) => !browser.thirdPartyModeEnabled,
          ),
        ];
      } catch (error, stackTrace) {
        _logger.warning('Unable to ask the browsers.', error, stackTrace);
      }
    }
    if (!mounted || question != _questions) {
      return;
    }
    final wasOn = _isOn;
    setState(() {
      // Who is trying it already doesn't need the first page again.
      _isOn |= isOn;
      _browsers = browsers;
    });
    if (_isOn && !wasOn) {
      _seen();
    }
  }

  Future<void> _turnOn() async {
    _count(OnboardingOutcome.done);
    await asyncRunTask((_) => AutofillSwitch.turnOn(context));
    if (mounted) {
      await _check();
    }
  }

  Future<void> _later() async {
    _count(OnboardingOutcome.later);
    // The card goes on with the next step instead of asking again.
    final stored = context.read<AppDataBloc>().updateSetup(
      widget.progress.vault.fileSource.uuid,
      (b) => b.putOff.add(SetupTask.autofill.name),
    );
    await closeWithMessage(context, AppLocalizations.of(context).setupPutOff);
    await stored;
  }

  Future<void> _openSite(String url) async {
    _count(OnboardingOutcome.done);
    var wasOpened = false;
    try {
      wasOpened = await DialogUtils.openUrl(url);
    } catch (error) {
      // Without details, which have the address.
      _logger.warning('Unable to open the site. ${error.runtimeType}');
    }
    if (!mounted) {
      return;
    }
    if (wasOpened) {
      setState(() => _wasSiteOpened = true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).unableToLaunchUrlNoHandler,
          ),
        ),
      );
    }
  }

  Future<void> _openBrowserSettings(BrowserAutofillStatus browser) async {
    final loc = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var wasOpened = false;
    try {
      wasOpened = await AutofillService().openBrowserAutofillSettings(
        browser.packageName,
      );
    } catch (error, stackTrace) {
      _logger.warning('Unable to open browser settings.', error, stackTrace);
    }
    if (!wasOpened) {
      messenger.showSnackBar(
        SnackBar(content: Text(loc.androidAutofillSettingsFailed)),
      );
    }
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return _isOn ? _tryPage(loc) : _switchPage(loc);
  }

  Widget _switchPage(AppLocalizations loc) {
    // What can fill in on a computer.
    final chrome = BrowserSettings.available(context);
    final safari = context.watch<KdbxBloc>().macAutofill != null;
    final place = AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS
        ? 'phone' // NON-NLS
        : chrome && safari
        ? 'both' // NON-NLS
        : safari
        ? 'mac' // NON-NLS
        : 'other'; // NON-NLS
    return SetupScaffold(
      key: const ValueKey('switch'),
      keyParts: _keyParts,
      title: loc.autofillSetupTitle,
      lead: loc.autofillSetupLead(place),
      children: [
        const SizedBox(height: 4),
        for (final (index, text) in [
          loc.autofillSetupOpen(place),
          loc.autofillSetupChoose(place),
          loc.autofillSetupReturn,
        ].indexed) ...[
          _Step(number: index + 1, text: text),
          const SizedBox(height: 14),
        ],
        const SizedBox(height: 10),
        SetupButton(
          label: loc.autofillSetupAction(place),
          busy: task != null,
          onPressed: _turnOn,
        ),
        const SizedBox(height: 8),
        SetupTextButton(label: loc.placeLater, onPressed: _later),
      ],
    );
  }

  Widget _tryPage(AppLocalizations loc) {
    final site = _site;
    return SetupScaffold(
      key: const ValueKey('try'),
      keyParts: _keyParts,
      title: loc.autofillTryTitle,
      lead: site == null
          ? loc.autofillTryAnywhere(thisDevice)
          : loc.autofillTrySite(thisDevice, site.$1),
      children: [
        for (final browser in _browsers) ...[
          SetupChoice(
            icon: const Icon(AppIcons.website, size: 26),
            title: loc.browserAutofillThirdPartyModeTitle(browser.label),
            subtitle: loc.browserAutofillThirdPartyModeSubtitle(browser.label),
            onTap: () => _openBrowserSettings(browser),
          ),
        ],
        const SizedBox(height: 24),
        if (site == null || _wasSiteOpened) ...[
          SetupButton(label: loc.placeDone, onPressed: _close),
        ],
        if (site != null) ...[
          if (_wasSiteOpened) ...[
            const SizedBox(height: 8),
            SetupTextButton(
              label: loc.autofillTryAgain(site.$1),
              onPressed: () => _openSite(site.$2),
            ),
          ] else ...[
            SetupButton(
              label: loc.autofillTryOpen(site.$1),
              onPressed: () => _openSite(site.$2),
            ),
            const SizedBox(height: 8),
            SetupTextButton(
              label: loc.placeLater,
              onPressed: () {
                _count(OnboardingOutcome.later);
                _close();
              },
            ),
          ],
        ],
      ],
    );
  }

  /// The login is there by now, but [AutofillSetupScreen.progress] can be from
  /// before that.
  Set<KeyPart> get _keyParts => {
    ...widget.progress.keyParts,
    if (widget.entry != null) ...{
      KeyPart.middle,
    },
  };
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: Text(
              number.toString(),
              textScaler: TextScaler.noScaling,
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(text, style: theme.textTheme.bodyLarge),
            ),
          ),
        ],
      ),
    );
  }
}
