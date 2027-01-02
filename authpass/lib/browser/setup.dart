import 'dart:async';
import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'desktop_browser.dart';
import 'look.dart';
import 'pairing.dart';
import 'passkeys.dart';
import 'pictures.dart';
import 'presence.dart';
import 'smoke.dart';

/// Connects Chrome and says when it has to ask. The databases it may use are
/// in the list that Safari and other apps share with it.
class Setup extends StatefulWidget {
  Setup(
    this.demo, {
    required this.openDatabase,
    required this.visible,
    this.locksByItself = false,
  }) : super(key: ObjectKey(demo.profile));

  final Demo demo;

  /// Leads to the databases in AuthPass.
  final VoidCallback openDatabase;

  /// Whether these settings are on screen. They stay built while hidden.
  final ValueListenable<bool> visible;

  /// Whether AuthPass locks after some time without input.
  final bool locksByItself;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final selected = <Database>{};
  Frequency? _chosen;

  /// Opening the vault shows who is there. Until AuthPass locks again, another
  /// check is for people who want to be stricter.
  Frequency get frequency =>
      _chosen ??
      (widget.demo.followsApp && widget.locksByItself
          ? Frequency.never
          : Frequency.recent);
  String? installation;
  bool installationFailed = false;
  String? hostStatus;
  bool changingHost = false;
  DesktopBrowser get browser => widget.demo.browser;
  bool get _storeFirefox =>
      const bool.fromEnvironment('AUTHPASS_MSIX') && // NON-NLS
      browser == DesktopBrowser.firefox;

  Future<T?> _host<T>(String method) =>
      demoChannel.invokeMethod<T>(method, browser.name);

  Future<void> _changeHost(Future<void> Function() action) async {
    if (changingHost) {
      return;
    }
    setState(() => changingHost = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => changingHost = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    // With only one database there is nothing to choose.
    if (widget.demo.available case [final only]) {
      selected.add(only);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkHost());
    widget.visible.addListener(_shown);
  }

  @override
  void dispose() {
    widget.visible.removeListener(_shown);
    super.dispose();
  }

  // Another copy may have changed the registration since launch.
  void _shown() {
    if (widget.visible.value) {
      unawaited(_checkHost());
    }
  }

  // The panel is built at launch, before anyone opens it. Only look here.
  // Registering or repairing needs a click.
  Future<void> _checkHost() async {
    final target = browser;
    final result = await _host<String>('hostStatus'); // NON-NLS
    if (mounted && target == browser) {
      setState(() => hostStatus = result);
    }
  }

  Future<String?> register({required bool remove}) async {
    var result = await _host<String>(
      remove ? 'removeHost' : 'registerHost', // NON-NLS
    );
    // The first time, macOS asks for the folder. Say what to click there.
    if (mounted && result == nonNls('folder')) {
      final loc = AppLocalizations.of(context);
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(loc.chromeFolderTitle),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  browser == DesktopBrowser.firefox
                      ? loc.firefoxFolderDetails
                      : loc.chromeFolderDetails,
                ),
                const SizedBox(height: 16),
                const FolderPicture(),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(loc.dialogContinue),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) {
        return nonNls('cancelled');
      }
      result = await _host<String>('chooseHost'); // NON-NLS
    }
    if (mounted && result == nonNls('stale')) {
      final loc = AppLocalizations.of(context);
      final repair = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(loc.chromeRepair),
          content: Text(
            switch (browser) {
              DesktopBrowser.firefox => loc.firefoxRepairDetails,
              _ when Platform.isLinux => loc.chromeRepairDetailsLinux,
              _ when Platform.isWindows => loc.chromeRepairDetails,
              _ => loc.chromeRepairDetailsMac,
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(loc.chromeRepair),
            ),
          ],
        ),
      );
      if (!mounted || repair != true) {
        return result;
      }
      result = await _host<String>('repairHost'); // NON-NLS
    }
    if (mounted) {
      final loc = AppLocalizations.of(context);
      setState(() {
        if (result == nonNls('installed') || result == nonNls('removed')) {
          hostStatus = remove ? nonNls('missing') : nonNls('installed');
        }
        installationFailed = !const {
          'installed', // NON-NLS
          'removed', // NON-NLS
        }.contains(result);
        installation = switch (result) {
          'installed' => loc.chromeInstalled, // NON-NLS
          'removed' => loc.chromeRemoved, // NON-NLS
          'cancelled' => null, // NON-NLS
          _ when _storeFirefox => loc.firefoxStoreRegistrationBlocked,
          _ => loc.chromeRegistrationFailed,
        };
      });
    }
    return result;
  }

  Future<void> _pair() async {
    // Another copy may have changed the registration since launch.
    await _checkHost();
    if (!mounted) {
      return;
    }
    if (hostStatus != nonNls('installed')) {
      final result = await register(remove: false);
      if (!mounted || result != nonNls('installed')) {
        return;
      }
    }
    if ((browser == DesktopBrowser.firefox || await _openGuide()) && mounted) {
      widget.demo.start();
    }
  }

  /// Opens the guide in the selected browser. Returns whether pairing
  /// can go on.
  Future<bool> _openGuide() async {
    try {
      await _host<void>('openGuide'); // NON-NLS
    } on Exception catch (_) {
      if (mounted) {
        setState(() {
          installationFailed = true;
          final loc = AppLocalizations.of(context);
          installation = Platform.isLinux
              ? loc.chromeNotFoundLinux
              : Platform.isMacOS
              ? loc.browserNotFoundMac
              : loc.chromeNotFoundWindows;
        });
      }
      return false;
    }
    return true;
  }

  /// When to ask before filling.
  Widget _frequency(Profile profile) {
    final loc = AppLocalizations.of(context);
    final presence = profile.presence;
    final paired = profile.scope.isNotEmpty;
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) {
        final current = paired ? presence.frequency : frequency;
        return Padding(
          padding: cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                smoke
                    ? 'Simulate authentication before filling in Chrome' // NON-NLS
                    : Platform.isLinux
                    ? loc.chromeAskLinux
                    : Platform.isWindows
                    ? loc.chromeAskWindows
                    : loc.chromeAskMac,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SegmentedButton<Frequency>(
                showSelectedIcon: false,
                segments: [
                  for (final option in Frequency.values) ...[
                    ButtonSegment(
                      value: option,
                      label: Text(
                        option.label(loc),
                        key: smokeKey(option.name),
                      ),
                    ),
                  ],
                ],
                selected: {current},
                onSelectionChanged:
                    !presence.configured ||
                        presence.checking ||
                        widget.demo.saving
                    ? null
                    : (choice) {
                        if (paired) {
                          unawaited(widget.demo.changeFrequency(choice.single));
                        } else {
                          setState(() => _chosen = choice.single);
                        }
                      },
              ),
              if (current == Frequency.never && widget.demo.followsApp) ...[
                Hint(loc.chromeNeverMac),
              ] else if (current == Frequency.never) ...[
                Notice(
                  loc.chromeNeverWarning,
                  error: true,
                  icon: AppIcons.warning,
                ),
              ] else ...[
                Hint(loc.chromeBetweenChecks),
              ],
              if (presence.failed && paired && !presence.adding) ...[
                Notice(loc.chromeFailed, error: true),
              ],
            ],
          ),
        );
      },
    );
  }

  /// What went wrong or changed, whatever the state is.
  List<Widget> _notices(AppLocalizations loc) {
    final demo = widget.demo;
    final profile = demo.profile;
    final installing = !smoke && !demo.saving && !demo.requestedUnlock;
    // Pairing registers the helper by itself. Offer it only to a paired
    // Chrome that can't reach AuthPass any more.
    final broken =
        installing &&
        profile != null &&
        profile.scope.isNotEmpty &&
        hostStatus != null &&
        hostStatus != nonNls('installed');
    return [
      // A failed save can also end the session and close the chooser.
      if (demo.saveFailed) ...[
        Notice(loc.chromeSaveFailed, error: true),
      ],
      if (demo.linked case final link?) ...[
        Notice(
          loc.browserLinked(link.origin, link.saved),
          strong: link.origin,
          icon: AppIcons.link,
        ),
        PageActions(
          children: [
            OutlinedButton.icon(
              onPressed: demo.busy || !demo.canSave(link.entry.file)
                  ? null
                  : () => unawaited(demo.undoLink(link)),
              icon: const Icon(AppIcons.linkOff),
              label: Text(loc.browserUndoLink),
            ),
          ],
        ),
      ],
      if (demo.savedOnly) ...[
        Notice(loc.chromeSavedOnly),
      ],
      if (demo.savedForForm) ...[
        Notice(loc.chromeSavedNotFilled),
      ],
      if (demo.passkeyNotice case final notice?) ...[
        switch (notice) {
          PasskeyNotice.savedOnly => Notice(loc.chromePasskeySavedOnly),
          PasskeyNotice.failed => Notice(
            loc.chromePasskeyCreateFailed,
            error: true,
          ),
        },
      ],
      // Without the database, the state already says what to do.
      if (demo.fileError && (profile == null || demo.ready)) ...[
        Notice(loc.chromeReopen, error: true),
      ],
      if (demo.expired &&
          profile == null &&
          !demo.saving &&
          !demo.storageError) ...[
        Notice(loc.chromePairingExpired, error: true),
      ],
      if (profile != null && (profile.outdated || profile.tooOld)) ...[
        profile.tooOld
            ? Notice(loc.chromeExtensionTooOld, error: true)
            : Notice(loc.chromeExtensionOutdated),
        PageActions(
          children: [
            OutlinedButton.icon(
              onPressed: () => unawaited(
                DialogUtils.openUrl(
                  'https://authpass.app/docs/chrome-extension-manual/', // NON-NLS
                ),
              ),
              icon: const Icon(AppIcons.open),
              label: Text(loc.chromeUpdateExtension),
            ),
          ],
        ),
      ],
      if (broken) ...[
        Notice(
          switch (hostStatus) {
            'missing' => loc.chromeHelperMissing, // NON-NLS
            'stale' => loc.chromeOtherCopy, // NON-NLS
            _ when _storeFirefox => loc.firefoxStoreRegistrationBlocked,
            _ => loc.chromeOtherCopyBlocked,
          },
          error: true,
        ),
        // Registering never replaces a blocked one.
        if (hostStatus != nonNls('blocked')) ...[
          PageActions(
            children: [
              OutlinedButton(
                onPressed: () => register(remove: false),
                child: Text(loc.chromeRegister),
              ),
            ],
          ),
        ],
      ],
      if (installing) ...[
        if (installation case final message?) ...[
          Notice(message, error: installationFailed),
        ],
      ],
    ];
  }

  List<Widget> _connect(AppLocalizations loc) {
    final demo = widget.demo;
    return [
      StateHeader(
        AppIcons.extension,
        loc.chromeConnect,
        details: loc.chromeConnectInfo,
        action: smoke
            ? null
            : SizedBox(
                width: MediaQuery.textScalerOf(context).scale(168),
                child: DropdownButton<DesktopBrowser>(
                  isExpanded: true,
                  value: browser,
                  items: [
                    for (final target in DesktopBrowser.values.where(
                      (target) => target.available,
                    )) ...[
                      DropdownMenuItem(
                        value: target,
                        child: Text(
                          target.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                  onChanged: changingHost
                      ? null
                      : (target) {
                          if (target == null || target == browser) {
                            return;
                          }
                          setState(() {
                            demo.browser = target;
                            installation = null;
                            hostStatus = null;
                          });
                          unawaited(_checkHost());
                        },
                ),
              ),
      ),
      SettingsCard(
        children: [
          _Step(
            1,
            title: loc.chromeAddExtension,
            details: switch (browser) {
              DesktopBrowser.firefox when DesktopBrowser.firefoxRelease =>
                loc.firefoxInstall,
              DesktopBrowser.firefox => loc.firefoxPreviewInstall,
              _ => loc.chromeAddExtensionInfo,
            },
            action:
                browser == DesktopBrowser.firefox &&
                    !DesktopBrowser.firefoxRelease
                ? const SizedBox.shrink()
                : OutlinedButton.icon(
                    onPressed: changingHost
                        ? null
                        : () => unawaited(_openGuide()),
                    icon: const Icon(AppIcons.open),
                    label: Text(loc.chromeGetExtension),
                  ),
          ),
          _Step(
            2,
            title: loc.chromePairStep,
            details: loc.chromePairStepInfo,
            problem: !demo.configured
                ? Platform.isLinux
                      ? loc.chromePolkitUnavailable
                      : Platform.isWindows
                      ? loc.chromeHelloUnavailable
                      : loc.chromeTouchUnavailable
                : demo.available.isEmpty
                ? switch (demo.others.values) {
                    final open when open.contains(DatabaseState.unsaved) =>
                      loc.chromeDatabaseUnsaved,
                    final open when open.contains(DatabaseState.unlocated) =>
                      loc.chromeDatabaseUnlocated,
                    final open when open.isNotEmpty => loc.chromeTurnOnFirst,
                    _ => loc.chromeOpenFirst,
                  }
                : null,
            action: FilledButton(
              key: smokeKey('start'), // NON-NLS
              onPressed:
                  changingHost || demo.available.isEmpty || !demo.configured
                  ? null
                  : () => unawaited(_changeHost(_pair)),
              child: Text(loc.chromePair),
            ),
          ),
        ],
      ),
      Hint(_whenUnlocked(loc, widget.demo)),
      ..._unregister(loc),
    ];
  }

  List<Widget> _unregister(AppLocalizations loc) => [
    if (!smoke && !widget.demo.saving && hostStatus == nonNls('installed')) ...[
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: changingHost
              ? null
              : () => _changeHost(() async {
                  await register(remove: true);
                }),
          child: Text(loc.chromeRemove),
        ),
      ),
    ],
  ];

  List<Widget> _paired(AppLocalizations loc, Profile profile) {
    final demo = widget.demo;
    final theme = Theme.of(context);
    return [
      StateHeader(
        AppIcons.check,
        loc.browserPaired(browser.label),
        details: loc.chromeUsing(demo.databases.length, profile.scope.length),
        action: demo.followsApp
            ? null
            : OutlinedButton.icon(
                key: smokeKey('lock'), // NON-NLS
                onPressed: demo.lock,
                icon: const Icon(AppIcons.lock),
                label: Text(loc.chromeLock),
              ),
      ),
      Text(
        browser == DesktopBrowser.firefox ? loc.firefoxFill : loc.chromeField,
      ),
      Hint(_whenUnlocked(loc, demo)),
      SettingsCard(
        children: [
          if (!smoke) ...[
            SwitchListTile(
              contentPadding: cardPadding,
              title: Text(
                loc.chromeOtherSites,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Hint(loc.chromeOtherSitesInfo),
              value: demo.otherSites,
              onChanged: demo.saving || demo.busy
                  ? null
                  : (value) => unawaited(demo.changeOtherSites(value)),
            ),
          ],
          _frequency(profile),
          _Disconnect(demo),
        ],
      ),
    ];
  }

  List<Widget> _compare(AppLocalizations loc, Profile profile) {
    final demo = widget.demo;
    final theme = Theme.of(context);
    return [
      Text(loc.chromeCompare, style: theme.textTheme.headlineSmall),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          // The page in Chrome shows it in the same groups.
          child: Text(
            _groups(profile.code!),
            key: smokeKey('comparison'), // NON-NLS
            // Chrome shows the groups in this order in every language.
            textDirection: TextDirection.ltr,
            style: theme.textTheme.displayMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontFamily: AuthPassTheme.monoFontFamily,
              fontFeatures: AuthPassTheme.exactCharacters,
              fontWeight: FontWeight.bold,
              letterSpacing: 4,
            ),
          ),
        ),
      ),
      SettingsCard(
        children: [
          Padding(
            padding: cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loc.chromeSelectDatabases,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                for (final database in demo.available) ...[
                  CheckboxListTile(
                    dense: true,
                    // Leaves room for the buttons in the smallest window.
                    visualDensity: VisualDensity.compact,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    key: smokeKey(database.label.toLowerCase()),
                    title: Text(
                      database.label,
                      style: theme.textTheme.bodyLarge,
                    ),
                    value: selected.contains(database),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        selected.add(database);
                      } else {
                        selected.remove(database);
                      }
                    }),
                  ),
                ],
                if (selected.isEmpty) ...[
                  Hint(loc.chromeSelectOne),
                ],
              ],
            ),
          ),
          _frequency(profile),
        ],
      ),
    ];
  }

  List<Widget> _pairing(AppLocalizations loc, Profile profile) => [
    if (profile.awaitingStorage) ...[
      StateHeader(
        AppIcons.sync,
        loc.chromeWaitingForStorage,
        details: loc.chromeStorageHint,
      ),
    ] else if (profile.confirmed) ...[
      StateHeader(AppIcons.lock, loc.chromeConfirmPairing),
    ] else if (profile.comparing) ...[
      ..._compare(loc, profile),
    ] else ...[
      StateHeader(
        AppIcons.extension,
        loc.chromeWaiting,
        details: loc.chromeCompareHint,
        key: smokeKey('waiting'), // NON-NLS
      ),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: const ComparePicture(),
        ),
      ),
      Hint(
        browser == DesktopBrowser.firefox
            ? loc.firefoxCompare
            : loc.chromeCompareFind,
      ),
    ],
    PageActions(
      children: [
        TextButton(
          key: smokeKey('stop'), // NON-NLS
          onPressed: widget.demo.forget,
          child: Text(loc.cancel),
        ),
        if (profile.comparing &&
            !profile.confirmed &&
            !profile.awaitingStorage) ...[
          FilledButton(
            key: smokeKey('approve'), // NON-NLS
            onPressed: !profile.canApprove(selected)
                ? null
                : () => profile.approve(selected, frequency),
            child: Text(loc.chromeCodesMatch),
          ),
        ],
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final loc = AppLocalizations.of(context);
    final profile = demo.profile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        ..._notices(loc),
        if (demo.storageError) ...[
          StateHeader(
            AppIcons.error,
            loc.chromePairingUnavailable,
            details: Platform.isLinux
                ? loc.chromeResetLinux
                : Platform.isWindows
                ? loc.chromeResetWindows
                : loc.chromeResetMac,
          ),
          PageActions(
            children: [
              FilledButton(
                key: smokeKey('reset'), // NON-NLS
                onPressed: demo.saving ? null : demo.forget,
                child: Text(loc.chromeReset),
              ),
            ],
          ),
          // Also when resetting fails.
          if (profile == null) ...[
            ..._unregister(loc),
          ],
        ] else if (profile == null && demo.saving) ...[
          StateHeader(AppIcons.extension, loc.chromeDisconnecting),
        ] else if (profile == null) ...[
          ..._connect(loc),
        ] else if (profile.scope.isEmpty) ...[
          ..._pairing(loc, profile),
        ] else if (demo.locked) ...[
          _Unlock(
            demo,
            profile,
            openDatabase: widget.openDatabase,
            key: ValueKey(demo.generation),
          ),
        ] else ...[
          ..._paired(loc, profile),
        ],
      ],
    );
  }
}

/// The code in two groups, which are easier to compare.
String _groups(String code) => [
  code.substring(0, code.length ~/ 2),
  code.substring(code.length ~/ 2),
].join(' '); // NON-NLS

class _Step extends StatelessWidget {
  const _Step(
    this.number, {
    required this.title,
    required this.details,
    required this.action,
    this.problem,
  });

  final int number;
  final String title;
  final String details;
  final Widget action;

  /// Why this step isn't possible yet.
  final String? problem;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: cardPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            child: Text(
              number.toString(),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Beside(
                  action: action,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      Hint(details),
                    ],
                  ),
                ),
                if (problem case final problem?) ...[
                  Notice(problem),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ends the pairing. The last row of a [SettingsCard].
class _Disconnect extends StatelessWidget {
  const _Disconnect(this.demo);

  final Demo demo;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: cardPadding,
      child: Beside(
        action: TextButton(
          key: smokeKey('disconnect'), // NON-NLS
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: demo.forget,
          child: Text(loc.chromeDisconnect),
        ),
        child: Hint(loc.chromeDisconnectInfo),
      ),
    );
  }
}

String _whenUnlocked(AppLocalizations loc, Demo demo) =>
    demo.followsApp ? loc.chromeFollowsLock : loc.chromeAfterStart;

class _Unlock extends StatelessWidget {
  const _Unlock(
    this.demo,
    this.profile, {
    required this.openDatabase,
    super.key,
  });

  final Demo demo;
  final Profile profile;
  final VoidCallback openDatabase;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final presence = profile.presence;
    final states = demo.states.values;
    final usable = states.where((state) => state == DatabaseState.ready).length;
    final ready = usable > 0;
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          StateHeader(
            AppIcons.lock,
            loc.chromeLocked,
            key: smokeKey('locked'), // NON-NLS
            details: !ready
                ? loc.chromeOpenPaired(states.length)
                : usable < states.length
                ? loc.chromeUnlockSome(usable, states.length)
                : null,
          ),
          if (presence.failed && !presence.adding) ...[
            Notice(loc.chromeFailed, error: true),
          ],
          if (demo.requestedUnlock) ...[
            Notice(
              ready
                  ? loc.chromeUnlockFor(demo.unlockSite!)
                  : loc.chromeOpenPairedFor(demo.unlockSite!),
              icon: AppIcons.website,
              strong: demo.unlockSite,
              key: smokeKey('requested'), // NON-NLS
            ),
          ],
          PageActions(
            children: [
              if (demo.requestedUnlock ||
                  presence.checking ||
                  demo.opening) ...[
                TextButton(
                  key: smokeKey('cancel-unlock'), // NON-NLS
                  onPressed: demo.lock,
                  child: Text(loc.cancel),
                ),
              ],
              if (ready) ...[
                FilledButton(
                  key: smokeKey('unlock'), // NON-NLS
                  onPressed:
                      demo.opening || presence.checking || !demo.configured
                      ? null
                      : () => unawaited(demo.unlock()),
                  child: Text(
                    demo.opening ? loc.chromeOpening : loc.chromeUnlock,
                  ),
                ),
              ] else ...[
                FilledButton(
                  onPressed: openDatabase,
                  child: Text(loc.chromeOpenDatabase),
                ),
              ],
            ],
          ),
          Hint(_whenUnlocked(loc, demo)),
          SettingsCard(children: [_Disconnect(demo)]),
        ],
      ),
    );
  }
}
