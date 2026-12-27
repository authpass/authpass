import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Something worth knowing above a list, with one thing to do about it.
class Notice extends StatelessWidget {
  const Notice({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
    this.dismissText,
    this.onDismiss,
  });

  final IconData icon;
  final String text;
  final Widget action;
  final String? dismissText;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                TextButtonTheme(
                  data: TextButtonThemeData(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                  ),
                  child: action,
                ),
              ],
            ),
          ),
          if (onDismiss != null) ...[
            IconButton(
              icon: const Icon(AppIcons.close, size: 20),
              tooltip: dismissText,
              onPressed: onDismiss,
            ),
          ],
        ],
      ),
    );
  }
}
