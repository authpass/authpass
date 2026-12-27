import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:authpass_totp/totp.dart';
import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// The one-time code of a field at this moment, or why there is none.
class EntryCode {
  const EntryCode._(this.totp, {this.unsupported = false});

  factory EntryCode.read(KdbxFieldReader getString, KdbxKey key) {
    try {
      return EntryCode._(
        Totp.at(KdbxTotp.readField(getString, key), clock.now()),
      );
    } on FormatException catch (e) {
      return EntryCode._(null, unsupported: e is UnsupportedTokenException);
    }
  }

  final Totp? totp;

  /// Without a code: whether the token is fine, but of an unsupported kind.
  final bool unsupported;

  String errorText(AppLocalizations loc) => unsupported
      ? loc.otpUnsupportedTokenBody
      : loc.otpErrorMessageGeneration(loc.otpInvalidKeyBody);
}

/// Builds again every second, with the current code of a field.
class EntryCodeBuilder extends StatefulWidget {
  const EntryCodeBuilder({
    super.key,
    required this.getString,
    required this.fieldKey,
    required this.builder,
  });

  final KdbxFieldReader getString;
  final KdbxKey fieldKey;
  final Widget Function(BuildContext context, EntryCode code) builder;

  @override
  State<EntryCodeBuilder> createState() => _EntryCodeBuilderState();
}

class _EntryCodeBuilderState extends State<EntryCodeBuilder> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    EntryCode.read(widget.getString, widget.fieldKey),
  );
}

/// A code in two halves, which are easier to read and to type.
class CodeText extends StatelessWidget {
  const CodeText({super.key, required this.code, this.style});

  final String code;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final half = code.length.isEven ? code.length ~/ 2 : 0;
    final style = AuthPassTheme.monoStyle.merge(this.style);
    return Text.rich(
      style: style,
      TextSpan(
        children: [
          if (half > 0) ...[
            TextSpan(text: code.substring(0, half - 1)),
            // Not a space, because that would be read out and copied.
            TextSpan(
              text: code.substring(half - 1, half),
              style: const TextStyle(letterSpacing: 7),
            ),
          ],
          TextSpan(text: code.substring(half)),
        ],
      ),
    );
  }
}

/// How long a code is still valid.
class CodeRing extends StatelessWidget {
  const CodeRing({super.key, required this.totp, required this.color});

  final Totp totp;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          value: 1 - totp.elapsed / totp.period,
          strokeWidth: 3,
          color: color,
          backgroundColor: color.withValues(alpha: 0.3),
        ),
      ),
    );
  }
}
