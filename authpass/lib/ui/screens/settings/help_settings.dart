import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/about.dart';
import 'package:authpass/ui/screens/app_bar_menu.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class HelpSettings extends StatelessWidget {
  const HelpSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      children: [
        for (final action in AppBarMenu.helpActions(context)) ...[
          ListTile(
            leading: Icon(action.icon),
            title: Text(action.title),
            subtitle: action.subtitle == null ? null : Text(action.subtitle!),
            onTap: action.onSelected,
          ),
        ],
        ListTile(
          leading: const ImageIcon(AssetImage('assets/images/logo_icon.png')),
          title: Text(loc.menuItemAbout),
          subtitle: const AppVersion(),
          onTap: () {
            context.read<Analytics>().events.trackActionPressed(
              action: 'about',
            );
            AuthPassAboutDialog.openDialog(context);
          },
        ),
      ],
    );
  }
}

/// Says which version of the app this is, as soon as it is known.
class AppVersion extends HookWidget {
  const AppVersion({super.key});

  @override
  Widget build(BuildContext context) {
    final env = context.read<Env>();
    final info = useFuture(
      useMemoized(() async => await env.getAppInfo(), [env]),
    ).data;
    return Text(
      info == null
          ? AppLocalizations.of(context).aboutAppName
          : AppLocalizations.of(context).appVersion(info.versionLabel),
    );
  }
}
