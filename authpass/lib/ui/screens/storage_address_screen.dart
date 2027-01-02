import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_in_use.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Gives an account the new address of its server. Returns true if it has
/// another one now.
class StorageAddressScreen extends StatefulWidget {
  const StorageAddressScreen({super.key, required this.provider});

  final CloudStorageProvider provider;

  static Route<bool> route(CloudStorageProvider provider) => MaterialPageRoute(
    settings: const RouteSettings(name: '/storageAddress'),
    builder: (_) => StorageAddressScreen(provider: provider),
  );

  @override
  State<StorageAddressScreen> createState() => _StorageAddressScreenState();
}

class _StorageAddressScreenState extends State<StorageAddressScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _account = context.read<CloudStorageBloc>().accountById(
    widget.provider.id,
  );
  late final _address = TextEditingController(text: _account?.address);
  final _password = TextEditingController();
  bool _isBusy = false;

  @override
  void dispose() {
    _address.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() => _isBusy = true);
    final bool isChanged;
    try {
      isChanged = await CloudStorageAuthentication.useAddress(
        context,
        widget.provider,
        UrlUsernamePasswordResult(
          _address.text,
          _account?.user ?? CharConstants.empty,
          _password.text,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
    if (isChanged && mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final user = _account?.user;
    final vaults = StoredVault.of(
      widget.provider.id,
      storages: context.watch<CloudStorageBloc>(),
      appData: context.watch<AppData>(),
      opened: context.read<KdbxBloc>().openedFiles,
    );
    return Scaffold(
      appBar: AppBar(title: Text(loc.storageChangeAddress)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: Breakpoints.maxTextWidth,
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(loc.storageChangeAddressText),
                    const SizedBox(height: 16),
                    for (final (label, value) in [
                      (loc.storageAddressNow, _account?.address),
                      (loc.webDavAuthUser, user),
                    ]) ...[
                      if (value != null && value.isNotEmpty) ...[
                        Text(label, style: theme.textTheme.labelMedium),
                        Text(value),
                        const SizedBox(height: 16),
                      ],
                    ],
                    WebDavAddressField(
                      controller: _address,
                      label: loc.storageAddressNew,
                      enabled: !_isBusy,
                    ),
                    const SizedBox(height: 16),
                    SecretTextField(
                      child: TextFormField(
                        controller: _password,
                        enabled: !_isBusy,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: loc.webDavAuthPassword,
                        ),
                        onFieldSubmitted: (_) => _change(),
                        contextMenuBuilder: SecretTextField.contextMenu,
                      ),
                    ),
                    if (vaults.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Material(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (final vault in vaults) ...[
                              ListTile(
                                leading: const Icon(AppIcons.file),
                                title: Text(vault.source.displayName),
                                subtitle: Text(
                                  vault.isOpen
                                      ? loc.storageAddressCheckedNow
                                      : loc.storageAddressCheckedLater,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        loc.storageAddressSafe,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 20),
                    SetupButton(
                      label: loc.storageAddressCheck,
                      // Not behind a message about what went wrong.
                      busy:
                          _isBusy && (ModalRoute.isCurrentOf(context) ?? true),
                      onPressed: _change,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
