import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/widgets/code_field.dart';
import 'package:authpass/utils/constants.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What somebody types into an [AccountCodePart]. Whoever changes it has to
/// rebuild.
class AccountCodeInput {
  final text = TextEditingController();
  final focus = FocusNode();

  /// Null if no code went out yet.
  CloudAccountCode? sent;

  /// Why the last email was not sent.
  Object? sendError;
  bool wasSentAgain = false;

  /// Why AuthPass Cloud didn't take the code.
  CloudAccountRefusedException? refused;

  bool get _hasEnded =>
      (sent?.hasRunOut ?? false) ||
      switch (refused?.reason) {
        CloudAccountRefusal.expired || CloudAccountRefusal.ended => true,
        _ => false,
      };

  /// Null until it is complete.
  TypedCloudCode? get typed => switch (sent) {
    final sent? when !_hasEnded && text.text.length == sent.length => (
      sent: sent,
      code: text.text,
    ),
    _ => null,
  };

  /// Sends the code with [send]. Never throws, see [sendError].
  Future<void> run(
    Future<CloudAccountCode> Function(CloudAccountCode? before) send,
  ) async {
    final before = sent;
    try {
      final code = await send(before).timeout(_timeout);
      if (_isDisposed) {
        return;
      }
      if (code.secret != before?.secret) {
        text.clear();
      }
      sent = code;
      wasSentAgain = before != null;
      sendError = null;
      refused = null;
    } catch (error) {
      sendError = error;
    }
  }

  static const _timeout = Duration(seconds: 30);

  /// AuthPass Cloud didn't take the code. Another try replaces it.
  void refuse(CloudAccountRefusedException error) {
    refused = error;
    wasSentAgain = false;
    if (!_hasEnded) {
      text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.text.length,
      );
      focus.requestFocus();
    }
  }

  bool _isDisposed = false;

  void dispose() {
    _isDisposed = true;
    text.dispose();
    focus.dispose();
  }
}

/// The field for a code from the email to [address].
class AccountCodePart extends StatelessWidget {
  const AccountCodePart({
    super.key,
    required this.input,
    required this.address,
    required this.isBusy,
    required this.onChanged,
    required this.onSendAgain,
    this.onSubmitted,
  });

  final AccountCodeInput input;
  final String address;
  final bool isBusy;
  final VoidCallback onChanged;
  final VoidCallback onSendAgain;
  final VoidCallback? onSubmitted;

  String? _problem(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (input.sendError case final error?) {
      return emailProblem(context, error);
    }
    if (input._hasEnded) {
      return input.refused?.reason == CloudAccountRefusal.ended
          ? loc.cloudCodeEnded
          : loc.cloudCodeRanOut;
    }
    return switch (input.refused) {
      CloudAccountRefusedException(
        reason: CloudAccountRefusal.wrongCode,
        :final triesLeft,
      ) =>
        loc.cloudCodeWrong(triesLeft),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final problem = _problem(context);
    final sent = input.sent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          // The field says it, too.
          excluding: sent != null && !input._hasEnded,
          child: Text(
            loc.cloudAccountCodeFrom(address),
            style: theme.textTheme.titleSmall,
          ),
        ),
        const SizedBox(height: 8),
        if (sent != null && !input._hasEnded) ...[
          CodeField(
            controller: input.text,
            focusNode: input.focus,
            length: sent.length,
            label: loc.cloudAccountCodeFrom(address),
            hasError: input.refused != null,
            readOnly: isBusy,
            isCentered: false,
            onChanged: (_) {
              input.refused = null;
              onChanged();
            },
            onSubmitted: onSubmitted,
          ),
          const SizedBox(height: 8),
        ],
        if (problem != null || input.wasSentAgain) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              problem ?? loc.cloudAccountCodeSentAgain,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: problem == null ? null : theme.colorScheme.error,
              ),
            ),
          ),
        ],
        TextButton(
          onPressed: isBusy ? null : onSendAgain,
          child: Text(
            sent == null || input._hasEnded
                ? loc.cloudLinkNewEmail
                : loc.cloudLinkAgain,
          ),
        ),
      ],
    );
  }
}

/// Why AuthPass Cloud didn't send an email.
String emailProblem(BuildContext context, Object error) {
  final loc = AppLocalizations.of(context);
  if (error is! EmailRefusedException) {
    return loc.cloudEmailFailed;
  }
  return switch (error.reason) {
    EmailRefusal.tooMany => [
      loc.cloudTooManyTitle,
      tryEmailAgain(context, error.nextAt),
    ].join(CharConstants.newLine),
    EmailRefusal.invalid => loc.authPassCloudAuthEmailInvalid,
    EmailRefusal.notWanted => loc.cloudEmailNotWanted,
    EmailRefusal.ownAddress => loc.cloudAddressOwn,
    EmailRefusal.currentAddress => loc.cloudAddressSame,
  };
}

/// When the next email can go out.
@NonNls
String tryEmailAgain(BuildContext context, DateTime? nextAt) {
  final loc = AppLocalizations.of(context);
  return nextAt == null
      ? loc.cloudTooManyAgain('other', '')
      : loc.cloudTooManyAgain(
          switch (daysAgo(nextAt)) {
            0 => 'today',
            -1 => 'tomorrow',
            _ => 'other',
          },
          formatTime(context, nextAt),
        );
}
