import 'dart:async';
import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'look.dart';
import 'pairing.dart';
import 'pictures.dart';
import 'presence.dart';
import 'smoke.dart';

class Setup extends StatefulWidget {
  Setup(this.demo, {required this.openDatabase, this.visible})
    : super(key: ObjectKey(demo.profile));

  final Demo demo;

  /// Leads to the databases in AuthPass.
  final VoidCallback openDatabase;

  /// Whether these settings are on screen. They stay built while hidden.
  final ValueListenable<bool>? visible;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final selected = <Database>{};
  Frequency frequency = Frequency.recent;
  String? installation;
  bool installationFailed = false;
  String? hostStatus;

  /// Whether the last approval was for adding a database, to show next to it
  /// that it failed.
  bool adding = false;

  @override
  void initState() {
    super.initState();
    // With only one database there is nothing to choose.
    if (widget.demo.available case [final only]) {
      selected.add(only);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkHost());
    widget.visible?.addListener(_shown);
  }

  @override
  void dispose() {
    widget.visible?.removeListener(_shown);
    super.dispose();
  }

  // Another copy may have changed the registration since launch.
  void _shown() {
    if (widget.visible!.value) {
      unawaited(_checkHost());
    }
  }

  // The panel is built at launch, before anyone opens it. Only look here.
  // Registering or repairing needs a click.
  Future<void> _checkHost() async {
    final result = await demoChannel.invokeMethod<String>(
      'hostStatus', // NON-NLS
    );
    if (mounted) {
      setState(() => hostStatus = result);
    }
  }

  Future<String?> register({required bool remove}) async {
    var result = await demoChannel.invokeMethod<String>(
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
                Text(loc.chromeFolderDetails),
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
      result = await demoChannel.invokeMethod<String>('chooseHost'); // NON-NLS
    }
    if (mounted && result == nonNls('stale')) {
      final loc = AppLocalizations.of(context);
      final repair = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(loc.chromeRepair),
          content: Text(
            Platform.isWindows
                ? loc.chromeRepairDetails
                : loc.chromeRepairDetailsMac,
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
      result = await demoChannel.invokeMethod<String>('repairHost'); // NON-NLS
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
    if (await _openGuide() && mounted) {
      widget.demo.start();
    }
  }

  /// Opens the page in Chrome that continues there. Returns whether pairing
  /// can go on.
  Future<bool> _openGuide() async {
    try {
      await demoChannel.invokeMethod<void>('openGuide'); // NON-NLS
    } on Exception catch (_) {
      // The helper accepts the same Chrome only. Waiting would be in vain.
      if (Platform.isWindows) {
        if (mounted) {
          setState(() {
            installationFailed = true;
            installation = AppLocalizations.of(context).chromeNotFoundWindows;
          });
        }
        return false;
      }
      // The waiting text also says how to get there by hand.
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
                          adding = false;
                          unawaited(widget.demo.changeFrequency(choice.single));
                        } else {
                          setState(() => frequency = choice.single);
                        }
                      },
              ),
              if (current == Frequency.never) ...[
                Notice(
                  loc.chromeNeverWarning,
                  error: true,
                  icon: Icons.warning_amber,
                ),
              ] else ...[
                Hint(loc.chromeBetweenChecks),
              ],
              if (presence.failed && paired && !adding) ...[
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
      if (demo.savedOnly) ...[
        Notice(loc.chromeSavedOnly),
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
              icon: const Icon(Icons.open_in_new),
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
        Icons.extension_outlined,
        loc.chromeConnect,
        details: loc.chromeConnectInfo,
      ),
      SettingsCard(
        children: [
          _Step(
            1,
            title: loc.chromeAddExtension,
            details: loc.chromeAddExtensionInfo,
            action: OutlinedButton.icon(
              onPressed: () => unawaited(_openGuide()),
              icon: const Icon(Icons.open_in_new),
              label: Text(loc.chromeGetExtension),
            ),
          ),
          _Step(
            2,
            title: loc.chromePairStep,
            details: loc.chromePairStepInfo,
            problem: !demo.configured
                ? Platform.isWindows
                      ? loc.chromeHelloUnavailable
                      : loc.chromeTouchUnavailable
                : demo.available.isEmpty
                ? loc.chromeOpenFirst
                : null,
            action: FilledButton(
              key: smokeKey('start'), // NON-NLS
              onPressed: demo.available.isEmpty || !demo.configured
                  ? null
                  : () => unawaited(_pair()),
              child: Text(loc.chromePair),
            ),
          ),
        ],
      ),
      Hint(loc.chromeAfterStart),
      ..._unregister(loc),
    ];
  }

  List<Widget> _unregister(AppLocalizations loc) => [
    if (!smoke && !widget.demo.saving && hostStatus == nonNls('installed')) ...[
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => register(remove: true),
          child: Text(loc.chromeRemove),
        ),
      ),
    ],
  ];

  void _add(Database db) {
    adding = true;
    unawaited(widget.demo.add(db));
  }

  List<Widget> _paired(AppLocalizations loc, Profile profile) {
    final demo = widget.demo;
    final theme = Theme.of(context);
    return [
      StateHeader(
        Icons.check,
        loc.chromePaired,
        details: loc.chromeUsing(demo.databases.length, profile.scope.length),
        action: OutlinedButton.icon(
          key: smokeKey('lock'), // NON-NLS
          onPressed: demo.lock,
          icon: const Icon(Icons.lock_outline),
          label: Text(loc.chromeLock),
        ),
      ),
      Text(loc.chromeField),
      if (profile.presence.failed && adding) ...[
        Notice(loc.chromeFailed, error: true),
      ],
      _Databases(demo, onAdd: _add),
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
        Icons.sync,
        loc.chromeWaitingForStorage,
        details: loc.chromeStorageHint,
      ),
    ] else if (profile.confirmed) ...[
      StateHeader(Icons.lock_outline, loc.chromeConfirmPairing),
    ] else if (profile.comparing) ...[
      ..._compare(loc, profile),
    ] else ...[
      StateHeader(
        Icons.extension_outlined,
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
      Hint(loc.chromeCompareFind),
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
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 592),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              ..._notices(loc),
              if (demo.storageError) ...[
                StateHeader(
                  Icons.error_outline,
                  loc.chromePairingUnavailable,
                  details: Platform.isWindows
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
                StateHeader(Icons.extension_outlined, loc.chromeDisconnecting),
              ] else if (profile == null) ...[
                ..._connect(loc),
              ] else if (profile.scope.isEmpty) ...[
                ..._pairing(loc, profile),
              ] else if (demo.locked) ...[
                _Unlock(
                  demo,
                  profile,
                  openDatabase: widget.openDatabase,
                  onAdd: _add,
                  key: ValueKey(demo.generation),
                ),
              ] else ...[
                ..._paired(loc, profile),
              ],
            ],
          ),
        ),
      ),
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

/// The databases Chrome may use, whether it can use them now, and those it
/// could use as well.
class _Databases extends StatelessWidget {
  const _Databases(this.demo, {required this.onAdd});

  final Demo demo;
  final ValueSetter<Database> onAdd;

  Future<void> _remove(BuildContext context, Database db) async {
    final profile = demo.profile;
    if (profile?.scope.length == 1) {
      final loc = AppLocalizations.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(loc.chromeRemoveLastTitle),
          content: Text(loc.chromeRemoveLastDetails(demo.label(db))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(loc.chromeDisconnect),
            ),
          ],
        ),
      );
      if (confirmed != true || demo.profile != profile) {
        return;
      }
    }
    await demo.remove(db);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final others = demo.others;
    return SettingsCard(
      children: [
        _title(context, loc.chromeDatabases),
        for (final MapEntry(key: db, value: state) in demo.states.entries) ...[
          _DatabaseRow(
            demo.label(db),
            state,
            named: db.named,
            action: TextButton(
              onPressed: demo.saving
                  ? null
                  : () => unawaited(_remove(context, db)),
              child: Text(
                loc.chromeRemoveDatabase,
                semanticsLabel: loc.chromeRemoveDatabaseNamed(demo.label(db)),
              ),
            ),
          ),
        ],
        if (others.isNotEmpty) ...[
          _title(context, loc.chromeOtherDatabases),
          for (final MapEntry(key: db, value: state) in others.entries) ...[
            _DatabaseRow(
              demo.label(db),
              // “Ready” would sound as if Chrome could use it already.
              state == DatabaseState.ready ? null : state,
              action: OutlinedButton(
                onPressed:
                    state == DatabaseState.ready &&
                        demo.configured &&
                        demo.canChangeDatabases
                    ? () => onAdd(db)
                    : null,
                child: Text(
                  loc.chromeAddDatabase,
                  semanticsLabel: loc.chromeAddDatabaseNamed(demo.label(db)),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _title(BuildContext context, String text) => Padding(
    padding: cardPadding,
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _DatabaseRow extends StatelessWidget {
  const _DatabaseRow(
    this.label,
    this.state, {
    required this.action,
    this.named = true,
  });

  final String label;

  /// Null if there is nothing to say about it.
  final DatabaseState? state;
  final Widget action;

  /// Whether [label] is the name of the database.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final status = switch (state) {
      null => null,
      DatabaseState.ready => (
        Icons.check_circle_outline,
        loc.chromeDatabaseReady,
      ),
      DatabaseState.closed => (
        Icons.lock_outline,
        named ? loc.chromeDatabaseClosed : loc.chromeDatabaseNameless,
      ),
      DatabaseState.unsaved => (
        Icons.edit_outlined,
        loc.chromeDatabaseUnsaved,
      ),
      DatabaseState.disabled => (Icons.block, loc.chromeDatabaseDisabled),
    };
    return Padding(
      padding: cardPadding,
      child: Beside(
        action: action,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(label, style: theme.textTheme.bodyLarge),
            if (status case (final icon, final text)) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    applyTextScaling: true,
                    color: state == DatabaseState.ready
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  Expanded(child: Hint(text)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Unlock extends StatelessWidget {
  const _Unlock(
    this.demo,
    this.profile, {
    required this.openDatabase,
    required this.onAdd,
    super.key,
  });

  final Demo demo;
  final Profile profile;
  final VoidCallback openDatabase;
  final ValueSetter<Database> onAdd;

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
            Icons.lock_outline,
            loc.chromeLocked,
            key: smokeKey('locked'), // NON-NLS
            details: !ready
                ? loc.chromeOpenPaired(states.length)
                : usable < states.length
                ? loc.chromeUnlockSome(usable, states.length)
                : null,
          ),
          if (presence.failed) ...[
            Notice(loc.chromeFailed, error: true),
          ],
          if (demo.requestedUnlock) ...[
            Notice(
              ready
                  ? loc.chromeUnlockFor(demo.unlockSite!)
                  : loc.chromeOpenPairedFor(demo.unlockSite!),
              icon: Icons.language,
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
          _Databases(demo, onAdd: onAdd),
          SettingsCard(children: [_Disconnect(demo)]),
        ],
      ),
    );
  }
}
