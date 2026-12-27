import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:collection/collection.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for the name and the color of a vault. Null if somebody changed their
/// mind.
Future<(String, Color?)?> showNameAndColor(
  BuildContext context, {
  required String name,
  required Color? color,
}) => showDialog<(String, Color?)>(
  context: context,
  routeSettings: const RouteSettings(name: '/dialog/vaultNameAndColor'),
  builder: (_) => _NameAndColor(name: name, color: color),
);

class _NameAndColor extends StatefulWidget {
  const _NameAndColor({required this.name, required this.color});

  final String name;
  final Color? color;

  @override
  State<_NameAndColor> createState() => _NameAndColorState();
}

class _NameAndColorState extends State<_NameAndColor> {
  late final _name = TextEditingController(text: widget.name);
  late Color? _color =
      AuthPassTheme.defaultFileColors.firstWhereOrNull(
        (color) => color.toARGB32() == widget.color?.toARGB32(),
      ) ??
      widget.color;
  bool _isColorChanged = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) {
      Navigator.of(
        context,
      ).pop((name, _isColorChanged ? _color : widget.color));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.vaultNameAndColor),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: loc.vaultNameLabel),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            BlockPicker(
              availableColors: AuthPassTheme.defaultFileColors,
              pickerColor: _color ?? Colors.transparent,
              onColorChanged: (color) => setState(() {
                _color = color;
                _isColorChanged = true;
              }),
              layoutBuilder: (context, colors, child) => Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final color in colors) ...[
                    SizedBox.square(dimension: 44, child: child(color)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: Text(matLoc.cancelButtonLabel),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => TextButton(
            onPressed: _name.text.trim().isEmpty ? null : _save,
            child: Text(matLoc.saveButtonLabel),
          ),
        ),
      ],
    );
  }
}
