import 'package:authpass/autofill/android_passkey_switch.dart';
import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:autofill_service/autofill_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Android and Chrome have independent switches. Refresh both on return from
/// Settings, even if Android reports cancellation or Chrome reports nothing.
class AndroidAutofillSettings extends StatefulWidget {
  const AndroidAutofillSettings({super.key});

  @override
  State<AndroidAutofillSettings> createState() =>
      _AndroidAutofillSettingsState();
}

class _AndroidAutofillSettingsState extends State<AndroidAutofillSettings> {
  final _service = AutofillService();
  late final AppLifecycleListener _lifecycle;
  int _revision = 0;
  bool? _enabled;
  bool? _previews;
  bool? _inline;
  bool? _offerSave;
  bool? _passkeys;
  List<({String package, String? name})> _allowed = [];
  bool _checking = true;

  /// Android has had AutoFill since version 8.
  bool _supported = true;
  List<BrowserAutofillStatus> _browsers = [];

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final revision = ++_revision;
    if (!AndroidPopupSession.isLauncher &&
        !await _service.hasAutofillServicesSupport) {
      if (mounted) {
        setState(() {
          _checking = false;
          _supported = false;
        });
      }
      return;
    }
    bool? enabled;
    try {
      enabled = await _service.hasEnabledAutofillServices;
    } on PlatformException {
      // Keep the retry visible even if device policy blocks the query.
    }
    final previews = await AndroidPopupSession.previews();
    final inline = await AndroidPopupSession.inline();
    final offerSave = AndroidPopupSession.isLauncher
        ? await AndroidPopupSession.offerSave()
        : null;
    final passkeys = await AndroidPopupSession.passkeyStatus();
    final allowed = AndroidPopupSession.isLauncher
        ? await AndroidPopupSession.allowedApps()
        : _allowed;
    List<BrowserAutofillStatus> browsers;
    try {
      browsers = await _service.getBrowserAutofillStatus();
    } on PlatformException {
      browsers = [];
    }
    if (!mounted || revision != _revision) {
      return;
    }
    if (AndroidPopupSession.isLauncher) {
      context.read<Analytics?>()
        ?..trackSetting(UsageSetting.inlineSuggestions, inline)
        ..trackSetting(UsageSetting.previews, previews)
        ..trackSetting(UsageSetting.offerSave, offerSave ?? false)
        ..trackSetting(UsageSetting.passkeyProvider, passkeys);
    }
    setState(() {
      _checking = false;
      _enabled = enabled;
      _previews = previews;
      _inline = inline;
      _offerSave = offerSave;
      _passkeys = passkeys;
      _allowed = allowed;
      _browsers = browsers;
    });
  }

  Future<void> _changeProvider(bool enable) async {
    try {
      if (enable) {
        await _service.requestSetAutofillService();
      } else {
        await _service.disableAutofillServices();
      }
    } on PlatformException {
      _settingsFailed();
    }
    if (mounted) {
      await _refresh();
    }
  }

  Future<void> _removeAllowed(String package) async {
    final removed = await AndroidPopupSession.removeAllowedApp(package);
    if (!mounted) {
      return;
    }
    if (!removed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).autofillAllowedAppFailed),
        ),
      );
    }
    await _refresh();
  }

  void _settingsFailed() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).androidAutofillSettingsFailed,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (_checking) {
      return const LinearProgressIndicator();
    }
    if (!_supported) {
      return ListTile(
        leading: const Icon(AppIcons.autofillOff),
        title: Text(loc.androidAutofillUnsupported),
      );
    }
    return Column(
      children: [
        if (_enabled case final enabled?) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.autofill),
            title: Text(loc.androidAutofillTitle),
            subtitle: Text(
              enabled ? loc.androidAutofillOn : loc.androidAutofillOff,
            ),
            value: enabled,
            onChanged: _changeProvider,
          ),
        ] else ...[
          ListTile(
            leading: const Icon(AppIcons.refresh),
            title: Text(loc.androidAutofillUnknown),
            onTap: _refresh,
          ),
        ],
        if (_browsers.isEmpty) ...[
          ListTile(
            leading: const Icon(AppIcons.website),
            title: const Text('Chrome'), // NON-NLS
            subtitle: Text(loc.androidAutofillBrowserUnknown),
            trailing: const Icon(AppIcons.refresh),
            onTap: _refresh,
          ),
        ],
        for (final browser in _browsers) ...[
          ListTile(
            leading: const Icon(AppIcons.website),
            title: Text(
              browser.thirdPartyModeEnabled
                  ? browser.label
                  : loc.browserAutofillThirdPartyModeTitle(browser.label),
            ),
            subtitle: Text(
              browser.thirdPartyModeEnabled
                  ? loc.androidAutofillBrowserOn
                  : loc.browserAutofillThirdPartyModeSubtitle(browser.label),
            ),
            trailing: const Icon(AppIcons.open),
            onTap: () async {
              if (!await _service.openBrowserAutofillSettings(
                browser.packageName,
              )) {
                _settingsFailed();
              }
            },
          ),
        ],
        if (_passkeys case final enabled?) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.key),
            title: Text(loc.passkeys),
            subtitle: Text(
              enabled ? loc.androidPasskeysOn : loc.androidPasskeysOff,
            ),
            value: enabled,
            onChanged: (enable) async {
              await AndroidPasskeySwitch.change(context, enable: enable);
              if (mounted) {
                await _refresh();
              }
            },
          ),
        ],
        // Before Android 12, there is no menu which could show accounts.
        if (AndroidPopupSession.isLauncher) ...[
          SwitchListTile(
            secondary: const Icon(AppIcons.identity),
            title: Text(loc.androidAutofillPreviews),
            subtitle: Text(loc.androidAutofillPreviewsHelp),
            value: _previews == true,
            onChanged: (value) async {
              final saved = await AndroidPopupSession.setPreviews(value);
              if (!context.mounted) {
                return;
              }
              if (!saved) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(loc.androidAutofillPreviewsFailed)),
                );
              }
              await _refresh();
            },
          ),
          SwitchListTile(
            secondary: const Icon(AppIcons.keyboard),
            title: Text(loc.androidAutofillInline),
            subtitle: Text(loc.androidAutofillInlineHelp),
            value: _inline == true,
            onChanged: (value) async {
              final saved = await AndroidPopupSession.setInline(value);
              if (!context.mounted) {
                return;
              }
              if (!saved) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(loc.androidAutofillInlineFailed)),
                );
              }
              await _refresh();
            },
          ),
          SwitchListTile(
            secondary: const Icon(AppIcons.save),
            title: Text(loc.androidOfferSave),
            subtitle: Text(loc.androidOfferSaveHelp),
            value: _offerSave == true,
            onChanged: (value) async {
              final saved = await AndroidPopupSession.setOfferSave(value);
              if (!context.mounted) {
                return;
              }
              if (!saved) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(loc.androidOfferSaveFailed)),
                );
              }
              await _refresh();
            },
          ),
          if (_allowed.isNotEmpty) ...[
            ListTile(
              leading: const Icon(AppIcons.checkCircle),
              title: Text(loc.autofillAllowedApps),
              subtitle: Text(loc.autofillAllowedAppsHelp),
            ),
          ],
          for (final (:package, :name) in _allowed) ...[
            ListTile(
              // Below the text of the heading, which has the icon.
              leading: const SizedBox.shrink(),
              title: Text(
                name ?? package,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: name == null ? null : Text(package),
              trailing: IconButton(
                icon: const Icon(AppIcons.remove),
                tooltip: loc.autofillAllowedAppRemove(name ?? package),
                onPressed: () => _removeAllowed(package),
              ),
            ),
          ],
        ],
      ],
    );
  }
}
