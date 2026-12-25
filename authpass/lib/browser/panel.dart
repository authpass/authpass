import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'open_files.dart';
import 'page.dart';
import 'pairing.dart';
import 'request_screen.dart';
import 'smoke.dart';

/// The window of the AutoFill settings. It is next to AuthPass, not inside of
/// it, so it has to apply the preferences itself.
class ChromePanel extends StatelessWidget {
  const ChromePanel(
    this.demo,
    this.visible, {
    required this.files,
    this.appData,
    this.appDataChanged,
    super.key,
  });

  final Demo demo;
  final PreviewVisibility visible;
  final OpenFiles files;
  final AppData? appData;
  final Stream<AppData>? appDataChanged;

  @override
  Widget build(BuildContext context) => StreamBuilder<AppData>(
    stream: appDataChanged,
    initialData: appData,
    builder: (context, snapshot) {
      final preferences = snapshot.data;
      final density = switch (preferences?.themeVisualDensity) {
        null => null,
        final value => VisualDensity(horizontal: value, vertical: value),
      };
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: chromeLocalizations,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: preferences?.locale,
        theme: chromeTheme(Brightness.light, density: density),
        darkTheme: chromeTheme(Brightness.dark, density: density),
        themeMode: switch (preferences?.theme) {
          AppDataTheme.light => ThemeMode.light,
          AppDataTheme.dark => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        builder: (context, child) => switch (preferences?.themeFontSizeFactor) {
          null => child!,
          final factor => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(factor)),
            child: child!,
          ),
        },
        home: Builder(builder: _settings),
      );
    },
  );

  Widget _settings(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          focusNode: visible.backFocus,
          tooltip: loc.chromeBack,
          icon: const Icon(Icons.arrow_back),
          onPressed: () => visible.value = false,
        ),
        title: Text(
          smoke
              ? 'AuthPass  ·  Simulated authentication' // NON-NLS
              : loc.autofillPageTitle,
        ),
      ),
      body: AutofillPage(
        files,
        demo: demo,
        openDatabase: () => visible.value = false,
        visible: visible,
      ),
    );
  }
}
