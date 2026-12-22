import 'dart:async';
import 'dart:io';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'pairing.dart';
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

  Future<void> register({required bool remove}) async {
    final result = await demoChannel.invokeMethod<String>(
      remove ? 'removeHost' : 'registerHost',
    );
    if (mounted) {
      setState(() {
        installation = switch (result) {
          'installed' =>
            'Helper registered. Open the AuthPass extension in Chrome.',
          'removed' => 'Helper registration removed.',
          'cancelled' => null,
          _ => AppLocalizations.of(context).chromeRegistrationFailed,
        };
      });
    }
  }

  Widget settings(Profile profile) {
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
                  ? 'Simulate authentication before filling in Chrome'
                  : Platform.isWindows
                  ? 'Ask for Windows Hello before filling in Chrome'
                  : 'Ask for Touch ID or Apple Watch before filling in Chrome',
            ),
            const SizedBox(height: 6),
            SegmentedButton<Frequency>(
              showSelectedIcon: false,
              segments: [
                for (final option in Frequency.values) ...[
                  ButtonSegment(
                    value: option,
                    label: Text(option.label, key: smokeKey(option.name)),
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
              const Text(neverWarning),
            ] else ...[
              const Text(
                'Between checks, another program controlling this profile could request a fill.',
              ),
            ],
            if (presence.failed && paired) ...[
              const Text('Authentication failed or was cancelled.'),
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
            if (demo.fileError) ...[
              const Text(
                'Reopen and save your paired databases in AuthPass before unlocking Chrome access.',
              ),
            ],
            if (demo.storageError) ...[
              Text('Pairing unavailable', style: title),
              Text(
                Platform.isWindows
                    ? 'Check Windows Hello and your saved pairing. Reset the pairing to connect again.'
                    : 'Check Keychain access and Touch ID or Apple Watch. Reset the pairing to connect again.',
              ),
              FilledButton(
                key: smokeKey('reset'),
                onPressed: demo.saving ? null : demo.forget,
                child: const Text('Reset pairing'),
              ),
            ] else if (profile == null && demo.saving) ...[
              const Text('Disconnecting Chrome…'),
            ] else if (profile == null) ...[
              Text('Connect a Chrome profile', style: title),
              const Text(
                'Choose from saved databases already open in AuthPass. Chrome access starts locked each time. Use only test accounts in this preview.',
              ),
              if (!demo.configured) ...[
                Text(
                  Platform.isWindows
                      ? 'Windows Hello is unavailable. Set it up and restart AuthPass to pair.'
                      : 'Set up Touch ID or Apple Watch and restart AuthPass to pair.',
                ),
              ] else if (demo.available.isEmpty) ...[
                const Text('Open a database in AuthPass first.'),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: smokeKey('start'),
                onPressed: demo.available.isEmpty || !demo.configured
                    ? null
                    : demo.start,
                child: const Text('Pair Chrome'),
              ),
            ] else if (profile.scope.isNotEmpty && demo.locked) ...[
              _Unlock(demo, profile, key: ValueKey(demo.generation)),
            ] else if (profile.scope.isNotEmpty) ...[
              Text('Chrome paired', style: title),
              Text(
                'Allowed databases · ${profile.scope.map(demo.label).join(', ')}',
              ),
              const SizedBox(height: 16),
              const Text('Click a login field in Chrome and choose AuthPass.'),
              const Text('To change access, disconnect and pair again.'),
              if (!smoke) ...[
                SwitchListTile(
                  title: Text(loc.chromeOtherSites),
                  subtitle: Text(loc.chromeOtherSitesInfo),
                  value: demo.otherSites,
                  onChanged: demo.saving || demo.busy
                      ? null
                      : demo.setOtherSites,
                ),
              ],
              settings(profile),
            ] else ...[
              if (profile.awaitingStorage) ...[
                Text('Waiting for Chrome to save the pairing', style: title),
                const Text('If Chrome cannot save, cancel and try again.'),
              ] else if (profile.confirmed) ...[
                Text('Confirm pairing in AuthPass', style: title),
              ] else if (profile.comparing) ...[
                Text('Do the codes match?', style: title),
                Text(
                  profile.code!,
                  key: smokeKey('comparison'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const Text('Choose the databases this profile may use.'),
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
                  key: smokeKey('approve'),
                  onPressed: !profile.canApprove(selected)
                      ? null
                      : () => profile.approve(selected, frequency),
                  child: const Text('Codes match · Pair'),
                ),
              ] else ...[
                Text(
                  'Waiting for Chrome',
                  key: smokeKey('waiting'),
                  style: title,
                ),
                const Text('Click Compare codes in Chrome within 90 seconds.'),
              ],
              TextButton(
                key: smokeKey('stop'),
                onPressed: demo.forget,
                child: const Text('Cancel'),
              ),
            ],
            if (!smoke &&
                !demo.saving &&
                !demo.requestedUnlock &&
                (profile == null || profile.scope.isNotEmpty)) ...[
              const Divider(height: 32),
              const Text(
                'Chrome setup',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                Platform.isWindows
                    ? loc.chromeWindowsHelper
                    : loc.chromeMacHelper,
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => register(remove: false),
                    child: const Text('Register helper'),
                  ),
                  if (profile == null) ...[
                    TextButton(
                      onPressed: () => register(remove: true),
                      child: const Text('Remove registration'),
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
    final presence = profile.presence;
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chrome access locked',
            key: smokeKey('locked'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            'Paired with Chrome · ${scope.map(demo.label).join(', ')}',
          ),
          if (!demo.available.toSet().containsAll(scope)) ...[
            const Text(
              'Reopen paired databases from Recent in AuthPass, then return to Chrome autofill preview. '
              'If you save changes, request a new fill. If you used the file picker, disconnect and pair again.',
            ),
          ],
          if (demo.requestedUnlock) ...[
            Text(
              'Unlock to choose a login for ${demo.unlockSite}',
              key: smokeKey('requested'),
            ),
          ],
          if (presence.failed) ...[
            const Text('Authentication failed or was cancelled.'),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: smokeKey('unlock'),
            onPressed:
                demo.opening ||
                    !demo.available.toSet().containsAll(scope) ||
                    presence.checking ||
                    !demo.configured
                ? null
                : () => unawaited(demo.unlock()),
            child: Text(demo.opening ? 'Opening databases…' : 'Unlock'),
          ),
          if (demo.requestedUnlock || presence.checking || demo.opening) ...[
            TextButton(
              key: smokeKey('cancel-unlock'),
              onPressed: demo.lock,
              child: const Text('Cancel'),
            ),
          ],
        ],
      ),
    );
  }
}
