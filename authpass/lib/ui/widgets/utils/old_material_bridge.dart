import 'package:material_ui/material_ui.dart';

/// Gives the theme and the localizations of the app to packages which still use
/// the Material library of the Flutter SDK, for example `filesystem_picker` and
/// `percent_indicator`.
///
/// Without this, some of them throw, and others ignore the dark theme. Only the
/// colors, text styles, density and platform reach them, but no themes of single
/// components.
///
/// Remove this once no package imports `package:flutter/material.dart`.
class OldMaterialBridge extends StatelessWidget {
  const OldMaterialBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Deprecated from the start, because it is only meant for the migration.
    // ignore: deprecated_member_use
    return MaterialUiCompatibilityBridge(
      // The bridge also replaces the colors of icons and selected text, which
      // the app would take from the old library then.
      child: Theme(data: Theme.of(context), child: child),
    );
  }
}
