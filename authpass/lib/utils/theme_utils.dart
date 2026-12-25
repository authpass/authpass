import 'package:material_ui/material_ui.dart';

class ThemeUtil {
  static Color iconColor(ThemeData theme, Color? fileColor) {
    return fileColor ?? theme.colorScheme.onSurfaceVariant;
  }
}

extension ThemeDataExt on ThemeData {
  bool get isDarkTheme => brightness == Brightness.dark;

  Color iconColor(Color? fileColor) => ThemeUtil.iconColor(this, fileColor);
}
