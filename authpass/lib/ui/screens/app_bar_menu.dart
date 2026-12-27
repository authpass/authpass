import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/about.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/screens/manage_file.dart';
import 'package:authpass/ui/screens/password_generator.dart';
import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/logging_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/winsparkle_init_noop.dart'
    if (dart.library.io) 'package:authpass/utils/winsparkle_init.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('app_bar_menu');

class AppMenuAction {
  const AppMenuAction({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onSelected;
}

class AppBarMenu {
  static Iterable<PopupMenuEntry<VoidCallback>> createDefaultPopupMenuItems(
    BuildContext context,
    OpenedKdbxFiles openedKdbxFiles, {
    List<PopupMenuItem<VoidCallback>> Function(BuildContext context)?
    secondaryBuilder,
    bool isOnOpenFileScreen = false,
  }) {
    final openedFiles = openedKdbxFiles.values;
    final analytics = Provider.of<Analytics>(context, listen: false);
    final loc = AppLocalizations.of(context);
    return [
      PopupMenuItem(
        value: () {
          analytics.events.trackActionPressed(action: 'generatePassword');
          Navigator.of(context).push(
            PasswordGeneratorScreen.route(finishButton: FinishButtonStyle.save),
          );
        },
        child: ListTile(
          key: const ValueKey('openPasswordGenerator'),
          leading: const Icon(AppIcons.generate),
          title: Text(loc.menuItemGeneratePassword),
        ),
      ),
      PopupMenuItem(
        value: () {
          analytics.events.trackActionPressed(action: 'preferences');
          Navigator.of(context).push(PreferencesScreen.route());
        },
        child: ListTile(
          leading: const Icon(AppIcons.settings),
          title: Text(loc.menuItemPreferences),
        ),
      ),
      ...?(openedFiles.isNotEmpty != true
          ? null
          : (<PopupMenuEntry<VoidCallback>>[
              const PopupMenuDivider(),
            ]).followedBy(
              openedFiles.map(
                (file) => PopupMenuItem(
                  value: () {
                    analytics.events.trackActionPressed(action: 'manageFile');
                    Navigator.of(
                      context,
                      rootNavigator: true,
                    ).push(ManageFileScreen.route(file.fileSource));
                  },
                  child: ListTile(
                    leading: file.fileSource.displayIcon.iconData.widget(
                      color: file.openedFile.color,
                    ),
                    title: Text(file.fileSource.displayName),
                    subtitle: Text(
                      file.fileSource.location(loc),
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      maxLines: 1,
                    ),
                  ),
                ),
              ),
            )),
      if (!isOnOpenFileScreen) ...[
        PopupMenuItem(
          value: () {
            analytics.events.trackActionPressed(action: 'openFile');
            Navigator.of(
              context,
              rootNavigator: true,
            ).push(SelectFileScreen.route());
          },
          child: ListTile(
            key: const ValueKey('openAnotherFile'),
            leading: const Icon(AppIcons.openFile),
            title: Text(loc.menuItemOpenAnotherFile),
          ),
        ),
      ],
      PopupMenuItem(
        value: () {
          analytics.events.trackActionPressed(action: 'importPasswords');
          importIntoNewVault(context);
        },
        child: ListTile(
          key: const ValueKey('importPasswords'),
          leading: const Icon(AppIcons.import),
          title: Text(loc.importPasswordsAction),
        ),
      ),
      if (secondaryBuilder != null) ...secondaryBuilder(context),
      const PopupMenuDivider(),
      for (final action in helpActions(context)) ...[
        PopupMenuItem(
          value: action.onSelected,
          child: ListTile(
            leading: Icon(action.icon),
            title: Text(action.title),
            subtitle: action.subtitle == null ? null : Text(action.subtitle!),
          ),
        ),
      ],
      AuthPassAboutDialog.createAboutMenuItem(context),
    ];
  }

  /// Where to find help, for the menu and for the settings.
  static List<AppMenuAction> helpActions(BuildContext context) {
    final env = context.read<Env>();
    final events = context.read<Analytics>().events;
    final loc = AppLocalizations.of(context);
    return [
      if (AuthPassPlatform.isWindowsWinAutoUpdate) ...[
        AppMenuAction(
          icon: AppIcons.update,
          title: loc.menuItemCheckForUpdates,
          onSelected: winSparkleCheckUpdate,
        ),
      ],
      if (DialogUtils.sendLogsSupported()) ...[
        AppMenuAction(
          icon: AppIcons.email,
          title: loc.menuItemSupport,
          subtitle: loc.menuItemSupportSubtitle,
          onSelected: () {
            events.trackActionPressed(action: 'emailSupport');
            DialogUtils.sendLogs(context);
          },
        ),
      ],
      AppMenuAction(
        icon: AppIcons.support,
        title: loc.menuItemForum,
        subtitle: loc.menuItemForumSubtitle,
        onSelected: () async {
          events.trackActionPressed(action: 'forum');
          final url = env.forumUrlNewTopic(
            body: nonNls(
              '\n\n\n'
              'OS: ${AuthPassPlatform.operatingSystem} '
              '${AuthPassPlatform.operatingSystemVersion}\n'
              'App: ${(await env.getAppInfo()).longString}\n'
              '${await LoggingUtils.getDebugDeviceInfo()}',
            ),
            tags: [nonNls('fromapp')],
          );
          _logger.finer('opening url (${url.length}): $url');
          await DialogUtils.openUrl(url);
        },
      ),
      AppMenuAction(
        icon: AppIcons.help,
        title: loc.menuItemHelp,
        subtitle: loc.menuItemHelpSubtitle,
        onSelected: () {
          events.trackActionPressed(action: 'help');
          DialogUtils.openUrl(
            'https://authpass.app/docs/?utm_source=app'
            '&utm_medium=app_help&utm_campaign=app_help#documentation',
          );
        },
      ),
    ];
  }

  static PopupMenuButton<VoidCallback> createOverflowMenuButton(
    BuildContext context, {
    List<PopupMenuItem<VoidCallback>> Function(BuildContext context)? builder,
    List<PopupMenuItem<VoidCallback>> Function(BuildContext context)?
    secondaryBuilder,
    bool isOnOpenFileScreen = false,
  }) {
    final openedFiles = Provider.of<OpenedKdbxFiles>(context);
    return PopupMenuButton<VoidCallback>(
      key: const ValueKey('appBarOverflowMenu'),
      icon: const Icon(AppIcons.more),
      onSelected: (val) => val(),
      itemBuilder: (context) => [
        ...?(builder == null ? null : builder(context)),
        ...AppBarMenu.createDefaultPopupMenuItems(
          context,
          openedFiles,
          secondaryBuilder: secondaryBuilder,
          isOnOpenFileScreen: isOnOpenFileScreen,
        ),
      ],
    );
  }
}
