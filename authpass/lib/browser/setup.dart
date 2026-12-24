import 'dart:async';
import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

import 'pairing.dart';
import 'pictures.dart';
import 'presence.dart';
import 'smoke.dart';

class Setup extends StatefulWidget {
  Setup(this.demo) : super(key: ObjectKey(demo.profile));

  final Demo demo;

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkHost());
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
    if (mounted) {
      widget.demo.start();
      try {
        await demoChannel.invokeMethod<void>('openGuide'); // NON-NLS
      } on Exception catch (_) {
        // The waiting text also says how to get there by hand.
      }
    }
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
    final title = Theme.of(context).textTheme.headlineSmall;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            // A failed save can also end the session and close the chooser.
            if (demo.saveFailed) ...[
              Text(
                loc.chromeSaveFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (demo.fileError) ...[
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
              Text(
                loc.chromeChoose,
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
              // Windows registers without asking for a folder.
              if (!Platform.isWindows && hostStatus == nonNls('missing')) ...[
                const SizedBox(height: 12),
                Text(loc.chromeRegisterFirst),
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
              _Unlock(demo, profile, key: ValueKey(demo.generation)),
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
                Text(
                  profile.code!,
                  key: smokeKey('comparison'), // NON-NLS
                  style: Theme.of(context).textTheme.headlineMedium,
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
            if (!smoke &&
                !demo.saving &&
                !demo.requestedUnlock &&
                (profile == null || profile.scope.isNotEmpty)) ...[
              const Divider(height: 32),
              Text(
                loc.chromeSetupTitle,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                Platform.isWindows
                    ? loc.chromeWindowsHelper
                    : hostStatus == nonNls('stale')
                    ? loc.chromeMacOther
                    : loc.chromeMacHelper,
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => register(remove: false),
                    child: Text(loc.chromeRegister),
                  ),
                  if (profile == null) ...[
                    TextButton(
                      onPressed: () => register(remove: true),
                      child: Text(loc.chromeRemove),
                    ),
                  ],
                ],
              ),
              if (installation case final message?) ...[Text(message)],
            ],
          ],
        ),
      ),
    );
  }
}

class _Unlock extends StatelessWidget {
  const _Unlock(this.demo, this.profile, {super.key});

  final Demo demo;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final scope = profile.scope;
    final loc = AppLocalizations.of(context);
    final presence = profile.presence;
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
          Text(
            loc.chromePairedNames(scope.map(demo.label).join(', ')), // NON-NLS
          ),
          if (!demo.available.toSet().containsAll(scope)) ...[
            Text(loc.chromeRecentHint),
          ],
          if (demo.requestedUnlock) ...[
            Text(
              loc.chromeUnlockFor(demo.unlockSite!),
              key: smokeKey('requested'), // NON-NLS
            ),
          ],
          if (presence.failed) ...[
            Text(loc.chromeFailed),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: smokeKey('unlock'), // NON-NLS
            onPressed:
                demo.opening ||
                    !demo.available.toSet().containsAll(scope) ||
                    presence.checking ||
                    !demo.configured
                ? null
                : () => unawaited(demo.unlock()),
            child: Text(demo.opening ? loc.chromeOpening : loc.chromeUnlock),
          ),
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
