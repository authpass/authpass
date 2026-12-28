import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/mail/first_address_screen.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/widgets/copy_button.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Makes an address which belongs to no entry, and shows it.
Future<void> showNewAddress(BuildContext context) async {
  // What was tapped can be gone by then, for example in a wider window.
  final app = Navigator.of(context, rootNavigator: true).context;
  if (!await mayCreateAddress(context) || !app.mounted) {
    return;
  }
  await showDialog<void>(
    context: app,
    routeSettings: const RouteSettings(name: '/dialog/mail/new_address'),
    builder: (context) => const _NewAddressDialog(),
  );
}

class _NewAddressDialog extends StatefulWidget {
  const _NewAddressDialog();

  @override
  State<_NewAddressDialog> createState() => _NewAddressDialogState();
}

class _NewAddressDialogState extends State<_NewAddressDialog> {
  final _label = TextEditingController();
  bool _missing = false;
  bool _creating = false;
  String? _address;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final label = _label.text.trim();
    if (label.isEmpty || _creating) {
      setState(() => _missing = label.isEmpty);
      return;
    }
    final bloc = context.read<AuthPassCloudBloc>();
    setState(() {
      _missing = false;
      _creating = true;
    });
    await tryMailAction(context, () async {
      _address = await bloc.createMailbox(label: label);
    });
    if (mounted) {
      setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final navigator = Navigator.of(context);
    if (_address case final address?) {
      return AlertDialog(
        title: Text(loc.mailAddressFor(_label.text.trim())),
        scrollable: true,
        content: SelectableText(
          address,
          style: theme.textTheme.titleMedium?.merge(AuthPassTheme.monoStyle),
        ),
        actions: [
          TextButton(
            onPressed: navigator.pop,
            child: Text(loc.doneButtonLabel),
          ),
          CopyButton(text: address),
        ],
      );
    }
    final hint = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AlertDialog(
      title: Text(loc.mailNewAddress),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Text(loc.mailNewAddressBody),
            TextField(
              controller: _label,
              autofocus: true,
              enabled: !_creating,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: loc.mailNewAddressLabel,
                hintText: loc.mailNewAddressExample,
                errorText: _missing ? loc.mailNewAddressMissing : null,
                errorMaxLines: 2,
              ),
              // Keeps the keyboard if something is missing.
              onEditingComplete: _create,
            ),
            Text(loc.mailNewAddressTip, style: hint),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: navigator.pop,
          child: Text(loc.cancel),
        ),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: Text(loc.mailCreateAddress),
        ),
      ],
    );
  }
}
