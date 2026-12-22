import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/platform.dart';
// Match the Material library used by PreferencesScreen.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class AutoLockPreference extends StatelessWidget {
  const AutoLockPreference({super.key, required this.timeout});

  final IdleTimeout timeout;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    String label(IdleTimeout option) => option == IdleTimeout.never
        ? loc.lockNever
        : loc.timeoutMinutes(option.duration!.inMinutes);
    return ListTile(
      leading: const Icon(Icons.lock_clock),
      title: Text(loc.idleLockTitle),
      subtitle: Text(
        AuthPassPlatform.isMacOS
            ? loc.desktopIdleLockHelp
            : loc.idleLockTimerHelp,
      ),
      trailing: DropdownButton<IdleTimeout>(
        value: timeout,
        items: [
          for (final option in IdleTimeout.values) ...[
            DropdownMenuItem(value: option, child: Text(label(option))),
          ],
        ],
        onChanged: (option) async {
          if (option == null || option == timeout) {
            return;
          }
          try {
            await context.read<AppDataBloc>().update<void>((builder, _) {
              builder.idleLockMinutes = option.storedMinutes;
            });
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(loc.timeoutUpdateFailed)),
              );
            }
          }
        },
      ),
    );
  }
}
