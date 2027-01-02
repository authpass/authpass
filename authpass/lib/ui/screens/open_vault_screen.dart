import 'dart:async';
import 'dart:io' as io;

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/file_source_web_none.dart'
    if (dart.library.js_interop) 'package:authpass/bloc/kdbx/file_source_web.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_vaults_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file/file.dart';
import 'package:file_selector/file_selector.dart';
import 'package:filesystem_picker/filesystem_picker.dart';
import 'package:logging/logging.dart';
import 'package:macos_secure_bookmarks/macos_secure_bookmarks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.open_vault_screen');

/// The places a vault can be opened from.
class OpenVaultScreen extends StatefulWidget {
  const OpenVaultScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/openVault'),
    builder: (context) => const OpenVaultScreen(),
  );

  @override
  State<OpenVaultScreen> createState() => _OpenVaultScreenState();
}

class _OpenVaultScreenState extends State<OpenVaultScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final places = StoragePlace.of(context);
    return SetupScaffold(
      title: loc.openVaultTitle,
      children: [
        SetupChoice(
          key: const ValueKey('openLocalFile'),
          icon: const Icon(AppIcons.localFile),
          title: loc.databaseStorageDevice,
          subtitle: loc.openVaultDeviceHint,
          onTap: _openLocalOrInternalFile,
        ),
        for (final place in [
          ...places.where((place) => place.provider is AuthPassCloudProvider),
          ...places.where((place) => place.provider is! AuthPassCloudProvider),
        ]) ...[
          SetupChoice(
            key: place.key,
            icon: place.provider.displayIcon.iconData.widget(),
            title: place.provider is WebDavProvider && !place.hasOwnName
                ? loc.openVaultWebDav
                : place.name(loc),
            subtitle: switch (place.provider) {
              WebDavProvider() when place.isKnownAccount => loc.openVaultWebDav,
              WebDavProvider() => loc.openVaultWebDavHint,
              AuthPassCloudProvider() => loc.openVaultCloudHint,
              _ => place.detail,
            },
            onTap: () => _loadFromCloudStorage(place),
          ),
        ],
        SetupChoice(
          key: const ValueKey('downloadFromUrl'),
          icon: const Icon(AppIcons.link),
          title: loc.databaseStorageUrl,
          subtitle: loc.openVaultUrlHint,
          onTap: _loadFromUrl,
        ),
      ],
    );
  }

  Future<void> _openCredentials(FileSource source) =>
      Navigator.of(context).push(CredentialsScreen.route(source));

  Future<void> _loadFromUrl() async {
    context.read<Analytics>().trackStorage(
      StorageOperation.choose,
      StorageBackend.url,
    );
    final source = await showDialog<FileSourceUrl>(
      context: context,
      builder: (context) => SelectUrlDialog(),
    );
    if (source != null && mounted) {
      await _openCredentials(source);
    }
  }

  Future<void> _loadFromCloudStorage(StoragePlace place) async {
    final cs = place.provider;
    context.read<Analytics>().trackStorage(
      StorageOperation.choose,
      StorageBackend.cloud(cs.type),
    );
    if (cs is AuthPassCloudProvider) {
      await Navigator.of(context).push(CloudVaultsScreen.route(cs));
      return;
    }
    final source = await place.choose(context, CloudStorageOpenConfig());
    if (source != null && mounted) {
      await _openCredentials(source.fileSource);
    }
  }

  Future<void> _openLocalOrInternalFile() async {
    context.read<Analytics>().trackStorage(
      StorageOperation.choose,
      StorageBackend.localOrPicker,
    );
    try {
      // on windows this can throw permission errors.
      // e.g. https://github.com/authpass/authpass/issues/301
      // https://forum.authpass.app/t/authpass-on-windows-11-cannot-open-a-local-kdbx-file-tries-to-access-my-music-folder/503
      final kdbxFiles = await _containsKdbxFiles(
        await PathUtils().getAppDocDirectory(ensureCreated: false),
      );
      if (!mounted) {
        return;
      }
      if (kdbxFiles) {
        await showModalBottomSheet<void>(
          context: context,
          routeSettings: const RouteSettings(name: '/openfileLocal/chooser'),
          builder: (context) => OpenFileBottomSheet(
            openFilePickerWritable: _openLocalFile,
          ),
        );
        return;
      }
      _logger.fine('No kdbx files found, open FilePickerWritable');
    } catch (e, stackTrace) {
      _logger.fine(
        'Error while checking app doc directory for kdbx files.',
        e,
        stackTrace,
      );
      if (!mounted) {
        return;
      }
      context.read<Analytics>().trackError(ErrorSource.openLocalFile);
    }
    await _openLocalFile();
  }

  Future<void> _openLocalFile() async {
    if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
      await _openIosAndAndroidLocalFilePicker();
      return;
    }
    final file = await openFile();
    if (file == null) {
      return;
    }
    final FileSource source;
    if (AuthPassPlatform.isWeb) {
      source = await FileSourceWeb.fromPickedFile(
        file,
        uuid: AppDataBloc.createUuid(),
      );
    } else {
      source = FileSourceLocal(
        FileSourceLocal.localFile(file.path),
        uuid: AppDataBloc.createUuid(),
        macOsSecureBookmark: AuthPassPlatform.isMacOS
            ? await SecureBookmarks().bookmark(io.File(file.path))
            : null,
        filePickerIdentifier: null,
      );
    }
    if (mounted) {
      await _openCredentials(source);
    }
  }

  Future<void> _openIosAndAndroidLocalFilePicker() async {
    final picker = MobileFilePicker(context);
    final selected = await picker.pick(context);
    if (!mounted || !picker.isCurrent || selected == null) {
      return;
    }
    final identifier = selected.info.toJsonString();
    final existing = context.read<AppData>().recentAndroidDocument(identifier);
    if (AndroidPopupSession.isAutofill &&
        existing != null &&
        !existing.autofillEnabledOrDefault) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).autofillExcludedVault),
        ),
      );
      return;
    }
    await _openCredentials(
      FileSourceLocal(
        FileSourceLocal.localFile(selected.path),
        uuid: existing?.uuid ?? AppDataBloc.createUuid(),
        filePickerIdentifier: identifier,
        initialCachedContent: FileContent(selected.bytes),
      ),
    );
  }

  Future<bool> _containsKdbxFiles(Directory dir) async {
    if (!dir.existsSync()) {
      return false;
    }
    await for (final f in dir.list(recursive: true)) {
      if (f is Directory) {
        continue;
      }
      _logger.finest('contains: ${dir.path}');
      if (f.path.endsWith(Env.KeePassExtension)) {
        // NON-NLS
        return true;
      }
    }
    return false;
  }
}

class OpenFileBottomSheet extends StatelessWidget {
  const OpenFileBottomSheet({
    super.key,
    required this.openFilePickerWritable,
  });

  final Future<void> Function() openFilePickerWritable;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: 16,
        bottom: MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const ImageIcon(AssetImage('assets/images/logo_icon.png')),
            title: Text(loc.internalFile),
            subtitle: Text(loc.internalFileSubtitle),
            onTap: () async {
              final rootDirectory = await PathUtils().getAppDocDirectory(
                ensureCreated: true,
              );
              if (!context.mounted) {
                return;
              }
              _logger.fine('Opening picker for $rootDirectory');
              final filePath = await FilesystemPicker.open(
                context: context,
                rootDirectory: rootDirectory,
                fsType: FilesystemType.file,
                allowedExtensions: [AppConstants.kdbxExtension],
                fileTileSelectMode: FileTileSelectMode.wholeTile,
              );
              if (filePath == null) {
                _logger.fine('User canceled FilesystemPicker.');
                return;
              }
              if (!context.mounted) {
                return;
              }
              await Navigator.of(context).push(
                CredentialsScreen.route(
                  FileSourceLocal(
                    FileSourceLocal.localFile(filePath),
                    uuid: AppDataBloc.createUuid(),
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(AppIcons.localFile),
            title: Text(loc.filePicker),
            subtitle: Text(loc.filePickerSubtitle),
            onTap: () async {
              await openFilePickerWritable();
            },
          ),
        ],
      ),
    );
  }
}

class SelectUrlDialog extends StatefulWidget {
  @override
  _SelectUrlDialogState createState() => _SelectUrlDialogState();
}

class _SelectUrlDialogState extends State<SelectUrlDialog> {
  final _formKey = GlobalKey<FormState>();
  Uri? _enteredUrl;

  String? Function(String? urlString) _parseUrl(AppLocalizations loc) {
    return (urlString) {
      try {
        final uri = Uri.parse(urlString!);
        if (!uri.scheme.startsWith(nonNls('http'))) {
          // NON-NLS
          _logger.fine(
            'User entered url with invalid schema ${FormatUtils.anonymizeUrl(urlString)}',
          );
          return loc.loadFromUrlErrorEnterFullUrl;
        }
        _enteredUrl = uri;
        return null;
      } on FormatException catch (e) {
        _logger.fine(
          'User entered invalid url ${FormatUtils.anonymizeUrl(urlString!)}',
          e,
        );
        return loc.loadFromUrlErrorInvalidUrl;
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.loadFromUrl),
      content: Form(
        key: _formKey,
        child: TextFormField(
          validator: _parseUrl(loc),
          onSaved: _parseUrl(loc),
          decoration: InputDecoration(
            icon: const Icon(AppIcons.download),
            labelText: loc.loadFromUrlEnterUrl,
            hintText: nonNls('https://'),
          ),
          keyboardType: TextInputType.url,
          autofocus: true,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(loc.cancel),
        ),
        TextButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              _formKey.currentState!.save();
              Navigator.of(
                context,
              ).pop(FileSourceUrl(_enteredUrl, uuid: AppDataBloc.createUuid()));
            } else {
              Navigator.of(context).pop();
            }
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}
