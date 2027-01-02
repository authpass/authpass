import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'look.dart';
import 'open_files.dart';
import 'page.dart';
import 'pairing.dart';
import 'request_screen.dart';
import 'smoke.dart';

/// The AutoFill settings as a page inside of AuthPass, for a Mac where Chrome
/// can't be connected.
Widget autofillPanel({required bool chromeFailed}) =>
    _AutofillPanel(chromeFailed: chromeFailed);

class _AutofillPanel extends StatefulWidget {
  const _AutofillPanel({required this.chromeFailed});

  final bool chromeFailed;

  @override
  State<_AutofillPanel> createState() => _AutofillPanelState();
}

class _AutofillPanelState extends State<_AutofillPanel> {
  late final _bloc = context.read<KdbxBloc>();
  late final _files = OpenFiles(_bloc);
  final _visible = PreviewVisibility(true);

  @override
  void initState() {
    super.initState();
    _visible.addListener(_close);
  }

  @override
  void dispose() {
    _visible.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) => ChromePanel(
    null,
    _visible,
    files: _files,
    appData: _bloc.appDataBloc.store.cachedValue,
    appDataChanged: _bloc.appDataBloc.store.onValueChanged,
    chromeFailed: widget.chromeFailed,
  );
}

/// The window of the AutoFill settings. It is next to AuthPass, not inside of
/// it, so it has to apply the preferences itself.
class ChromePanel extends StatelessWidget {
  const ChromePanel(
    this.demo,
    this.visible, {
    required this.files,
    this.appData,
    this.appDataChanged,
    this.chromeFailed = false,
    super.key,
  });

  /// Null where Chrome can't be connected.
  final Demo? demo;

  /// Whether this build could connect Chrome, but it didn't work here.
  final bool chromeFailed;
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
        localizationsDelegates: AppLocalizations.localizationsDelegates,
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
        home: Builder(
          builder: (context) => _settings(context, preferences),
        ),
      );
    },
  );

  Widget _settings(BuildContext context, AppData? preferences) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          focusNode: visible.backFocus,
          tooltip: loc.chromeBack,
          icon: const Icon(AppIcons.back),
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
        chromeFailed: chromeFailed,
        locksByItself: preferences?.idleTimeout != IdleTimeout.never,
      ),
    );
  }
}
