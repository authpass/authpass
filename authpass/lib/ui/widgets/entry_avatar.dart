import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// The picture of an entry: its own, the icon of its website, or a colored
/// tile with the first letter of its title.
class EntryAvatar extends StatelessWidget {
  const EntryAvatar({
    super.key,
    required this.vm,
    this.size = 40,
    this.isSelected = false,
  });

  final EntryViewModel vm;
  final double size;

  /// Whether this is on the color of a selected entry, which some tiles have
  /// themselves.
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    // It says nothing which the title doesn't.
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: EntryIcon(
          vm: vm,
          size: size,
          frame: (image) => _tile(
            Theme.of(context).colorScheme,
            child: SizedBox.square(dimension: size * 0.7, child: image),
          ),
          fallback: _buildOwn,
        ),
      ),
    );
  }

  Widget _tile(ColorScheme colors, {Color? color, required Widget child}) =>
      Container(
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: isSelected ? colors.surface : color ?? colors.surfaceContainer,
          borderRadius: BorderRadius.circular(size * 0.27),
        ),
        child: child,
      );

  Widget _buildOwn(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final entry = vm.entry;
    if (entry.customIcon case final icon?) {
      return _tile(
        colors,
        child: Image.memory(
          icon.data,
          width: size * 0.7,
          height: size * 0.7,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              Icon(AppIcons.key, size: size * 0.6),
        ),
      );
    }
    final icon = entry.icon.get() ?? KdbxIcon.Key;
    final letter = vm.label?.trim().characters.firstOrNull?.toUpperCase();
    // Every entry starts with the key, so nobody chose it.
    if (icon != KdbxIcon.Key) {
      return _tile(
        colors,
        child: PredefinedIcons.iconFor(icon).widget(
          color: colors.onSurfaceVariant,
          size: size * 0.6,
        ),
      );
    }
    final (background, foreground) = colors.letterTile(vm.entry.uuid.uuid);
    return _tile(
      colors,
      color: background,
      child: letter == null
          ? PredefinedIcons.iconFor(icon).widget(
              color: foreground,
              size: size * 0.6,
            )
          : Text(
              letter,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: foreground,
                fontSize: size * 0.45,
                fontWeight: FontWeight.bold,
                height: 1,
              ),
            ),
    );
  }
}
