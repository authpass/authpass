import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/choice_tile.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final appData = context.watch<AppData>();
    final events = context.read<Analytics>().events;
    final textSize = _rounded(appData.themeFontSizeFactor);

    void update(
      @NonNls String setting,
      Object? value,
      void Function(AppDataBuilder builder) change,
    ) {
      context.read<AppDataBloc>().update((builder, _) => change(builder));
      events.trackPreferences(setting: setting, to: '$value');
    }

    return Column(
      children: [
        ChoiceTile<AppDataTheme?>(
          icon: AppIcons.theme,
          title: loc.preferenceTheme,
          value: appData.theme,
          choices: [
            Choice(null, loc.preferenceSystemDefault),
            Choice(AppDataTheme.light, loc.preferenceThemeLight),
            Choice(AppDataTheme.dark, loc.preferenceThemeDark),
          ],
          onChanged: (value) =>
              update('theme', value, (builder) => builder.theme = value),
        ),
        ChoiceTile<double?>(
          icon: AppIcons.textSize,
          title: loc.preferenceTextScaleFactor,
          value: textSize,
          choices: _withCurrent(
            textSize,
            [
              Choice(null, loc.preferenceSystemDefault),
              for (final factor in const [0.8, 0.9, 1.1, 1.25, 1.5, 2.0]) ...[
                Choice(factor, _percent(loc, factor)),
              ],
            ],
            (factor) => _percent(loc, factor),
          ),
          onChanged: (value) => update(
            'themeFontSizeFactor',
            value,
            (builder) => builder.themeFontSizeFactor = value,
          ),
        ),
        ChoiceTile<double?>(
          icon: AppIcons.rowSize,
          title: loc.preferenceVisualDensity,
          value: appData.themeVisualDensity,
          choices: _withCurrent(
            appData.themeVisualDensity,
            [
              Choice(null, loc.preferenceDefault),
              Choice(-2, loc.preferenceRowsCompact),
              Choice(0, loc.preferenceRowsNormal),
              Choice(2, loc.preferenceRowsSpacious),
            ],
            (density) => NumberFormat.decimalPattern(
              loc.localeName,
            ).format(density),
          ),
          onChanged: (value) => update(
            'themeVisualDensity',
            value,
            (builder) => builder.themeVisualDensity = value,
          ),
        ),
        ChoiceTile<String?>(
          icon: AppIcons.language,
          title: loc.preferenceLanguage,
          value: appData.localeOverride,
          choices: _languages(loc),
          onChanged: (value) => update(
            'localeOverride',
            value,
            (builder) => builder.localeOverride = value,
          ),
        ),
      ],
    );
  }

  /// Earlier versions added up steps, which gave for example 1.5000000000000004.
  double? _rounded(double? value) =>
      value == null ? null : (value * 100).round() / 100;

  /// Earlier versions had more steps, so [value] can be between the [choices].
  List<Choice<double?>> _withCurrent(
    double? value,
    List<Choice<double?>> choices,
    String Function(double value) label,
  ) {
    if (choices.any((choice) => choice.value == value)) {
      return choices;
    }
    final next = choices.indexWhere(
      (choice) => (choice.value ?? value!) > value!,
    );
    return [...choices]..insert(
      next < 0 ? choices.length : next,
      Choice(value, label(value!)),
    );
  }

  String _percent(AppLocalizations loc, double factor) =>
      NumberFormat.percentPattern(loc.localeName).format(factor);

  List<Choice<String?>> _languages(AppLocalizations loc) => [
    Choice(null, loc.preferenceSystemDefault),
    for (final (locale, nativeName, name) in nonNls([
      ('de', 'Deutsch', loc.german),
      ('en', 'English', loc.english),
      ('lt', 'lietuviškai', loc.lithuanian),
      ('ru', 'русский', loc.russian),
      ('uk', 'українська', loc.ukrainian),
      ('fr', 'Français', loc.french),
      ('es', 'Español', loc.spanish),
      ('id', 'Bahasa Indonesia', loc.indonesian),
      ('tr', 'Türkçe', loc.turkish),
      ('he', 'עִבְרִית', loc.hebrew),
      ('it', 'Italiano', loc.italian),
      ('zh', '简体中文', loc.chineseSimplified),
      ('zh_TW', '繁體中文', loc.chineseTraditional),
      ('pt_BR', 'Português (Brasil)', loc.portugueseBrazilian),
      ('sk', 'Slovenčina', loc.slovak),
      ('nl', 'Nederlands', loc.dutch),
    ])) ...[
      Choice(locale, nativeName, detail: name == nativeName ? null : name),
    ],
  ];
}
