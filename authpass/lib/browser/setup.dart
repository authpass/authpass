import 'dart:async';
import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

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
  String? hostStatus;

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
          setState(
            () => installation = AppLocalizations.of(
              context,
            ).chromeNotFoundWindows,
          );
        }
        return false;
      }
      // The waiting text also says how to get there by hand.
    }
    return true;
  }

  Widget settings(Profile profile) {
    final loc = AppLocalizations.of(context);
    final presence = profile.presence;
    final paired = profile.scope.isNotEmpty;
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) {
        final current = paired ? presence.frequency : frequency;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Text(
              smoke
                  ? 'Simulate authentication before filling in Chrome' // NON-NLS
                  : Platform.isWindows
                  ? loc.chromeAskWindows
                  : loc.chromeAskMac,
            ),
            const SizedBox(height: 6),
            SegmentedButton<Frequency>(
              showSelectedIcon: false,
              segments: [
                for (final option in Frequency.values) ...[
                  ButtonSegment(
                    value: option,
                    label: Text(option.label(loc), key: smokeKey(option.name)),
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
                        setState(() => frequency = choice.single);
                      }
                    },
            ),
            if (current == Frequency.never) ...[
              Text(loc.chromeNeverWarning),
            ] else ...[
              Text(
                loc.chromeBetweenChecks,
              ),
            ],
            if (presence.failed && paired) ...[
              Text(loc.chromeFailed),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final loc = AppLocalizations.of(context);
    final profile = demo.profile;
    final theme = Theme.of(context);
    final title = theme.textTheme.headlineSmall;
    final error = TextStyle(color: theme.colorScheme.error);
    // Pairing registers the helper by itself. Offer it only to a paired
    // Chrome that can't reach AuthPass any more.
    final broken =
        profile != null &&
        profile.scope.isNotEmpty &&
        hostStatus != null &&
        hostStatus != nonNls('installed');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            // A failed save can also end the session and close the chooser.
            if (demo.saveFailed) ...[
              Text(loc.chromeSaveFailed, style: error),
            ],
            // Without the database, the text below already says what to do.
            if (demo.fileError && (profile == null || demo.ready)) ...[
              Text(
                loc.chromeReopen,
              ),
            ],
            if (demo.storageError) ...[
              Text(loc.chromePairingUnavailable, style: title),
              Text(
                Platform.isWindows
                    ? loc.chromeResetWindows
                    : loc.chromeResetMac,
              ),
              FilledButton(
                key: smokeKey('reset'), // NON-NLS
                onPressed: demo.saving ? null : demo.forget,
                child: Text(loc.chromeReset),
              ),
            ] else if (profile == null && demo.saving) ...[
              Text(loc.chromeDisconnecting),
            ] else if (profile == null) ...[
              Text(loc.chromeConnect, style: title),
              if (demo.expired) ...[
                Text(loc.chromePairingExpired, style: error),
                const SizedBox(height: 8),
              ],
              Text(
                loc.chromeChoose,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => unawaited(_openGuide()),
                  child: Text(loc.chromeGetExtension),
                ),
              ),
              if (!demo.configured) ...[
                Text(
                  Platform.isWindows
                      ? loc.chromeHelloUnavailable
                      : loc.chromeTouchUnavailable,
                ),
              ] else if (demo.available.isEmpty) ...[
                Text(loc.chromeOpenFirst),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: smokeKey('start'), // NON-NLS
                onPressed: demo.available.isEmpty || !demo.configured
                    ? null
                    : () => unawaited(_pair()),
                child: Text(loc.chromePair),
              ),
            ] else if (profile.scope.isNotEmpty && demo.locked) ...[
              _Unlock(
                demo,
                profile,
                openDatabase: widget.openDatabase,
                key: ValueKey(demo.generation),
              ),
            ] else if (profile.scope.isNotEmpty) ...[
              Text(loc.chromePaired, style: title),
              Text(
                loc.chromeAllowed(
                  profile.scope.map(demo.label).join(', '), // NON-NLS
                ),
              ),
              const SizedBox(height: 16),
              Text(loc.chromeField),
              Text(loc.chromeChangeScope),
              if (!smoke) ...[
                SwitchListTile(
                  title: Text(loc.chromeOtherSites),
                  subtitle: Text(loc.chromeOtherSitesInfo),
                  value: demo.otherSites,
                  onChanged: demo.saving || demo.busy
                      ? null
                      : (value) => unawaited(demo.changeOtherSites(value)),
                ),
              ],
              settings(profile),
            ] else ...[
              if (profile.awaitingStorage) ...[
                Text(loc.chromeWaitingForStorage, style: title),
                Text(loc.chromeStorageHint),
              ] else if (profile.confirmed) ...[
                Text(loc.chromeConfirmPairing, style: title),
              ] else if (profile.comparing) ...[
                Text(loc.chromeCompare, style: title),
                // The page in Chrome shows it in the same groups.
                Text(
                  _groups(profile.code!),
                  key: smokeKey('comparison'), // NON-NLS
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontFamily: AuthPassTheme.monoFontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(loc.chromeSelectDatabases),
                for (final database in demo.available) ...[
                  CheckboxListTile(
                    dense: true,
                    key: smokeKey(database.label.toLowerCase()),
                    title: Text(database.label),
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
                  Text(loc.chromeSelectOne, style: error),
                ],
                settings(profile),
                const SizedBox(height: 8),
                FilledButton(
                  key: smokeKey('approve'), // NON-NLS
                  onPressed: !profile.canApprove(selected)
                      ? null
                      : () => profile.approve(selected, frequency),
                  child: Text(loc.chromeCodesMatch),
                ),
              ] else ...[
                Text(
                  loc.chromeWaiting,
                  key: smokeKey('waiting'), // NON-NLS
                  style: title,
                ),
                Text(loc.chromeCompareHint),
                const SizedBox(height: 16),
                const ComparePicture(),
                const SizedBox(height: 16),
                Text(loc.chromeCompareFind),
              ],
              TextButton(
                key: smokeKey('stop'), // NON-NLS
                onPressed: demo.forget,
                child: Text(loc.cancel),
              ),
            ],
            if (!smoke && !demo.saving && !demo.requestedUnlock) ...[
              if (broken) ...[
                const Divider(height: 32),
                Text(switch (hostStatus) {
                  'missing' => loc.chromeHelperMissing, // NON-NLS
                  'stale' => loc.chromeOtherCopy, // NON-NLS
                  _ => loc.chromeOtherCopyBlocked,
                }),
                // Registering never replaces a blocked one.
                if (hostStatus != nonNls('blocked')) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => register(remove: false),
                    child: Text(loc.chromeRegister),
                  ),
                ],
              ],
              if (profile == null && hostStatus == nonNls('installed')) ...[
                TextButton(
                  onPressed: () => register(remove: true),
                  child: Text(loc.chromeRemove),
                ),
              ],
              if (installation case final message?) ...[Text(message)],
            ],
          ],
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
    final scope = profile.scope;
    final loc = AppLocalizations.of(context);
    final presence = profile.presence;
    final ready = demo.ready;
    // A closed database has no name here.
    final open = scope.where(demo.available.contains);
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            loc.chromeLocked,
            key: smokeKey('locked'), // NON-NLS
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (open.isNotEmpty) ...[
            Text(
              loc.chromePairedNames(open.map(demo.label).join(', ')), // NON-NLS
            ),
          ],
          if (!ready) ...[
            Text(loc.chromeOpenPaired),
          ],
          if (demo.requestedUnlock) ...[
            Text(
              ready
                  ? loc.chromeUnlockFor(demo.unlockSite!)
                  : loc.chromeOpenPairedFor(demo.unlockSite!),
              key: smokeKey('requested'), // NON-NLS
            ),
          ],
          if (presence.failed) ...[
            Text(loc.chromeFailed),
          ],
          const SizedBox(height: 16),
          if (ready) ...[
            FilledButton(
              key: smokeKey('unlock'), // NON-NLS
              onPressed: demo.opening || presence.checking || !demo.configured
                  ? null
                  : () => unawaited(demo.unlock()),
              child: Text(demo.opening ? loc.chromeOpening : loc.chromeUnlock),
            ),
          ] else ...[
            FilledButton(
              onPressed: openDatabase,
              child: Text(loc.chromeOpenDatabase),
            ),
          ],
          if (demo.requestedUnlock || presence.checking || demo.opening) ...[
            TextButton(
              key: smokeKey('cancel-unlock'), // NON-NLS
              onPressed: demo.lock,
              child: Text(loc.cancel),
            ),
          ],
        ],
      ),
    );
  }
}
