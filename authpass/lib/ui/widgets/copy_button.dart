import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:material_ui/material_ui.dart';

/// Copies [text], and says so for a moment.
///
/// Set [isSecret] for a code.
class CopyButton extends StatefulWidget {
  const CopyButton({
    super.key,
    required this.text,
    this.isSecret = false,
    this.onCopied,
    this.style,
  });

  final String text;
  final bool isSecret;

  /// Called once the copy worked.
  final VoidCallback? onCopied;
  final ButtonStyle? style;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  Timer? _timer;

  Future<void> _copy() async {
    await copyText(widget.text, isSecret: widget.isSecret);
    if (!mounted) {
      return;
    }
    _timer?.cancel();
    setState(() {
      _timer = Timer(
        const Duration(seconds: 2),
        () => setState(() => _timer = null),
      );
    });
    widget.onCopied?.call();
  }

  @override
  void didUpdateWidget(CopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another text wasn't copied yet.
    if (oldWidget.text != widget.text) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final copied = _timer != null;
    return Semantics(
      liveRegion: copied,
      child: FilledButton.icon(
        style: widget.style,
        icon: Icon(copied ? AppIcons.check : AppIcons.copy, size: 20),
        label: Text(copied ? loc.entryCopied : loc.entryCopyAction),
        onPressed: _copy,
      ),
    );
  }
}
