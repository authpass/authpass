import 'package:material_ui/material_ui.dart';

import 'pairing.dart';
import 'smoke.dart';

class Setup extends StatefulWidget {
  Setup(this.demo) : super(key: ObjectKey(demo.profile));

  final Demo demo;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  final selected = <Database>{};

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
            ] else ...[
              if (profile.awaitingStorage) ...[
                Text('Waiting for Chrome to save the pairing', style: title),
                const Text('If Chrome cannot save, cancel and try again.'),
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
                    key: smokeKey(database.name),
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
                FilledButton(
                  key: smokeKey('approve'),
                  onPressed: selected.isEmpty
                      ? null
                      : () {
                          if (!profile.confirmation.isCompleted) {
                            profile.confirmation.complete(Set.of(selected));
                          }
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
