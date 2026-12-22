import 'dart:async';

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
            const Text(
              'Ask for Touch ID or Apple Watch before filling in Chrome',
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
              onSelectionChanged: !presence.configured || presence.checking
                  ? null
                  : (choice) {
                      if (paired) {
                        unawaited(presence.change(choice.single));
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
              const Text(
                'Any program running as you could then read passwords from the databases this browser may fill from.',
              ),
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
            if (profile == null) ...[
              Text('Connect a Chrome profile', style: title),
              const Text('Use sample databases for this session only.'),
              const SizedBox(height: 20),
              FilledButton(
                key: smokeKey('start'),
                onPressed: demo.start,
                child: const Text('Pair Chrome'),
              ),
            ] else if (profile.scope.isNotEmpty) ...[
              Text('Chrome connected', style: title),
              Text(
                'Allowed databases · ${profile.scope.map((d) => d.label).join(', ')}',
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
                Text('Confirm pairing on your Mac', style: title),
              ] else if (profile.comparing) ...[
                Text('Do the codes match?', style: title),
                Text(
                  profile.code!,
                  key: smokeKey('comparison'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const Text('Choose the sample databases this profile may use.'),
                for (final database in Database.values) ...[
                  CheckboxListTile(
                    dense: true,
                    key: smokeKey(database.name),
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
          ],
        ),
      ),
    );
  }
}
