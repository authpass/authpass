import 'dart:async';
import 'dart:io';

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
  final passwords = <Database, String>{};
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
          _ =>
            'Choose the Chrome NativeMessagingHosts folder. Check for an existing registration from another extension.',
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
        final current = paired || !presence.configured
            ? presence.frequency
            : frequency;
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
            if (!presence.configured) ...[
              const Text(
                'No Touch ID or Apple Watch configured. Use only the sample database passwords from the demo guide.',
              ),
            ],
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
              Text(
                demo.live
                    ? 'Reopen and save your paired databases in AuthPass before unlocking Chrome access.'
                    : 'A sample database is missing or changed. Rebuild the demo to restore the files.',
              ),
            ],
            if (demo.storageError) ...[
              Text('Pairing unavailable', style: title),
              Text(
                demo.live
                    ? 'Check Windows Hello and your saved pairing. Reset the pairing to connect again.'
                    : 'The pairing could not be verified. Check Keychain access, Mac authentication and whether the sample files changed. Reset this pairing before quitting.',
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
              Text(
                demo.live
                    ? 'Choose from saved databases already open in AuthPass. Chrome access starts locked each time. Use only test accounts in this preview.'
                    : 'This demo remembers the pairing. Sample databases start locked next time.',
              ),
              if (demo.live && !demo.configured) ...[
                const Text(
                  'Windows Hello is unavailable. Set it up and restart AuthPass to pair.',
                ),
              ] else if (demo.available.isEmpty) ...[
                const Text('Open a database in AuthPass first.'),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: smokeKey('start'),
                onPressed:
                    demo.available.isEmpty || (demo.live && !demo.configured)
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
                        passwords.remove(database);
                      }
                    }),
                  ),
                  if (!demo.configured && selected.contains(database)) ...[
                    TextField(
                      key: ValueKey(database),
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: '${database.label} sample password',
                      ),
                      onChanged: (value) =>
                          setState(() => passwords[database] = value),
                    ),
                  ],
                ],
                settings(profile),
                const SizedBox(height: 8),
                FilledButton(
                  key: smokeKey('approve'),
                  onPressed: !profile.canApprove(selected, passwords)
                      ? null
                      : () {
                          profile.approve(
                            selected,
                            demo.configured ? frequency : Frequency.never,
                            passwords,
                          );
                          setState(passwords.clear);
                        },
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
                !demo.live &&
                !demo.saving &&
                !demo.requestedUnlock &&
                (profile == null || profile.scope.isNotEmpty)) ...[
              const Divider(height: 32),
              const Text(
                'Chrome setup',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                'Install the AuthPass extension in Chrome. Register the helper in the demo profile’s NativeMessagingHosts folder, then pair.',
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

class _Unlock extends StatefulWidget {
  const _Unlock(this.demo, this.profile, {super.key});

  final Demo demo;
  final Profile profile;

  @override
  State<_Unlock> createState() => _UnlockState();
}

class _UnlockState extends State<_Unlock> {
  final passwords = <Database, String>{};

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final scope = widget.profile.scope;
    final presence = widget.profile.presence;
    return ListenableBuilder(
      listenable: presence,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            demo.live ? 'Chrome access locked' : 'Sample databases locked',
            key: smokeKey('locked'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            'Paired with Chrome · ${scope.map(demo.label).join(', ')}',
          ),
          if (demo.live && !demo.available.toSet().containsAll(scope)) ...[
            const Text(
              'Reopen paired databases from Recent in AuthPass, then return to Chrome autofill preview. '
              'If you save changes, request a new fill. If you used the file picker, disconnect and pair again.',
            ),
          ],
          if (demo.requestedUnlock) ...[
            Text(
              'Unlock to choose a login for ${demo.origin}',
              key: smokeKey('requested'),
            ),
          ],
          if (!demo.configured) ...[
            const Text('Use only the sample passwords from the demo guide.'),
            for (final db in scope) ...[
              TextField(
                obscureText: true,
                decoration: InputDecoration(
                  labelText: '${db.label} sample password',
                ),
                onChanged: (value) => setState(() => passwords[db] = value),
              ),
            ],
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
                    (!demo.configured &&
                        !scope.every(
                          (db) => passwords[db] == db.samplePassword,
                        ))
                ? null
                : () => unawaited(demo.unlock(passwords)),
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
