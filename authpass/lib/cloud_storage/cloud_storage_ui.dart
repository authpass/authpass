import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('authpass.cloud_storage_ui');

class CloudStorageSelector extends StatefulWidget {
  const CloudStorageSelector({
    super.key,
    required this.provider,
    this.browserConfig,
  });

  final CloudStorageProvider provider;
  final CloudStorageSelectorConfig? browserConfig;

  @override
  _CloudStorageSelectorState createState() => _CloudStorageSelectorState();

  static Route<T> route<T extends CloudStorageSelectorResult>(
    CloudStorageProvider provider, [
    CloudStorageSelectorConfig<T>? browserConfig,
  ]) => MaterialPageRoute<T>(
    settings: RouteSettings(name: '/cloudStorage/selector/${provider.type}'),
    builder: (context) => CloudStorageSelector(
      provider: provider,
      browserConfig: browserConfig,
    ),
  );
}

class _CloudStorageSelectorState extends State<CloudStorageSelector> {
  late bool _isSearch;

  /// The folder which the list shows.
  CloudStorageEntity? _folder;

  /// The storage didn't accept the sign-in. The provider may still have it, for
  /// example that of WebDAV, where the password can be right again later.
  bool _signInRefused = false;

  bool get _isSignedIn => widget.provider.isAuthenticated && !_signInRefused;

  @override
  void initState() {
    super.initState();
    widget.provider.loadSavedAuth().then((_) => _update());
    if (widget.browserConfig is CloudStorageBrowserConfig ||
        !(widget.provider.supportSearch)) {
      _isSearch = false;
    } else {
      _isSearch = true;
    }
  }

  /// Shows the list or the login button, whichever fits the provider now.
  void _update() {
    if (mounted) {
      setState(() {});
    }
  }

  /// Shows the login button again.
  void _onSignInRefused() => setState(() {
    _signInRefused = true;
    // The next sign-in can be another account.
    _folder = null;
  });

  Future<void> _signOut() async {
    final provider = widget.provider;
    try {
      final done = provider.logout();
      _update();
      await done;
      // Not earlier, as a folder can still finish loading until then.
      _folder = null;
      _update();
    } catch (e) {
      // Without the message, which could have a part of the credentials.
      _logger.severe('Unable to delete the sign-in (${e.runtimeType}).');
      try {
        // It would be back at the next start, so don't hide it until then.
        await provider.loadSavedAuth();
      } catch (e) {
        _logger.warning('Unable to load the sign-in (${e.runtimeType}).');
      }
      if (!mounted) {
        return;
      }
      _update();
      final loc = AppLocalizations.of(context);
      await DialogUtils.showErrorDialog(
        context,
        loc.signOutFailedTitle,
        loc.signOutFailedBody(provider.displayName),
        error: e,
        routeAppend: 'signOutFailed',
      );
    }
  }

  void _open(CloudStorageEntity file) => Navigator.of(context).pop(
    CloudStorageSelectorLoadResult(
      FileSourceCloudStorage(
        provider: widget.provider,
        fileInfo: file.toSimpleFileInfo(),
        uuid: AppDataBloc.createUuid(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final config = widget.browserConfig;
    final analytics = context.watch<Analytics>();
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.cloudStorageAppBarTitle(widget.provider.displayName)),
        actions: !_isSignedIn
            ? null
            : <Widget>[
                if (widget.provider is AuthPassCloudProvider) ...[
                  IconButton(
                    tooltip: loc.authPassCloudOpenWithShareCodeTooltip,
                    icon: const Icon(AppIcons.qrCode),
                    onPressed: () {
                      ShareCodeInputDialog.show(
                        context,
                        provider: widget.provider as AuthPassCloudProvider,
                      );
                    },
                  ),
                ],
                if (widget.browserConfig is CloudStorageOpenConfig) ...[
                  IconButton(
                    tooltip: loc.createNewFile,
                    onPressed: () async {
                      analytics.events.trackCreateFileAt(
                        cloudStorageId: widget.provider.type,
                        category: 'appbar',
                      );
                      await Navigator.of(context).push(
                        CreateFile.route(
                          target: CloudStorageSaveTarget(
                            provider: widget.provider,
                            parent: _folder,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(AppIcons.add),
                  ),
                ],
                IconButton(
                  tooltip: loc.logoutTooltip,
                  onPressed: _signOut,
                  icon: const Icon(AppIcons.signOut),
                ),
              ],
      ),
      floatingActionButton:
          widget.browserConfig is CloudStorageOpenConfig && _isSignedIn
          ? FloatingActionButton(
              onPressed: () async {
                analytics.events.trackCreateFileAt(
                  cloudStorageId: widget.provider.type,
                  category: 'fab',
                );
                await Navigator.of(context).push(
                  CreateFile.route(
                    target: CloudStorageSaveTarget(
                      provider: widget.provider,
                      parent: _folder,
                    ),
                  ),
                );
              },
              tooltip: loc.createNewFile,
              child: const Icon(AppIcons.add),
            )
          : null,
      body: !_isSignedIn
          ? Center(
              child: CloudStorageAuthentication(
                provider: widget.provider,
                onSuccess: () => setState(() => _signInRefused = false),
                onFileChosen: config is CloudStorageOpenConfig ? _open : null,
              ),
            )
          : Center(
              child:
                  widget.provider is CloudStorageFileChooser &&
                      config is CloudStorageOpenConfig
                  ? CloudStorageChosenFiles(
                      provider: widget.provider,
                      onSignInRefused: _onSignInRefused,
                      onChosen: _open,
                    )
                  : !_isSearch
                  ? CloudStorageBrowser(
                      onFolderChanged: (folder) => _folder = folder,
                      onSignInRefused: _onSignInRefused,
                      provider: widget.provider,
                      config: config is CloudStorageBrowserConfig
                          ? config
                          : CloudStorageBrowserConfig(isSave: false),
                    )
                  : CloudStorageSearch(
                      provider: widget.provider,
                      onSignInRefused: _onSignInRefused,
                    ),
            ),
    );
  }
}

/// The vaults of a [CloudStorageFileChooser] which AuthPass has access to, and a
/// way to choose another one.
class CloudStorageChosenFiles extends StatefulWidget {
  const CloudStorageChosenFiles({
    super.key,
    required this.provider,
    required this.onSignInRefused,
    required this.onChosen,
  });

  final CloudStorageProvider provider;

  /// The storage no longer accepts the sign-in.
  final VoidCallback onSignInRefused;
  final ValueChanged<CloudStorageEntity> onChosen;

  @override
  State<CloudStorageChosenFiles> createState() =>
      _CloudStorageChosenFilesState();
}

class _CloudStorageChosenFilesState extends State<CloudStorageChosenFiles>
    with TaskStateMixin {
  List<CloudStorageEntity>? _files;

  /// Only one browser at a time.
  bool _choosing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => asyncRunTask(() async {
    final SearchResponse response;
    try {
      response = await widget.provider.reach(widget.provider.list);
    } on StorageSignInRequiredException {
      if (mounted) {
        widget.onSignInRefused();
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _files = response.results.nonNulls.toList()
        ..sort(
          (a, b) => foldForSorting(
            a.name ?? CharConstants.empty,
          ).compareTo(foldForSorting(b.name ?? CharConstants.empty)),
        );
    });
  });

  Future<void> _choose() async {
    setState(() => _choosing = true);
    final CloudStorageEntity? file;
    try {
      file = await CloudStorageAuthentication.chooseFile(
        context,
        widget.provider,
      );
    } finally {
      if (mounted) {
        setState(() => _choosing = false);
      }
    }
    if (file != null && mounted) {
      widget.onChosen(file);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final files = _files;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              files != null && files.isEmpty
                  ? loc.cloudStorageNoChosenVaults(widget.provider.displayName)
                  : loc.cloudStorageChosenVaults(widget.provider.displayName),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 8),
          if (task != null) ...[
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          for (final file in files ?? const <CloudStorageEntity>[]) ...[
            ListTile(
              leading: const Icon(AppIcons.file),
              title: Text(file.name ?? CharConstants.empty),
              onTap: () => widget.onChosen(file),
            ),
          ],
          const SizedBox(height: 8),
          Center(
            child: LinkButton(
              icon: const Icon(AppIcons.openFile),
              onPressed: _choosing ? null : _choose,
              child: Text(
                files != null && files.isEmpty
                    ? loc.cloudStorageChooseVault
                    : loc.cloudStorageChooseAnotherVault,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CloudStorageSearch extends StatefulWidget {
  const CloudStorageSearch({
    super.key,
    required this.provider,
    required this.onSignInRefused,
  });

  final CloudStorageProvider provider;

  /// The storage no longer accepts the sign-in.
  final VoidCallback onSignInRefused;

  @override
  _CloudStorageSearchState createState() => _CloudStorageSearchState();
}

class _CloudStorageSearchState extends State<CloudStorageSearch>
    with TaskStateMixin {
  final _searchController = TextEditingController(text: Env.KeePassExtension);
  SearchResponse? _searchResponse;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final searchResponse = _searchResponse;
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: constraints.copyWith(maxWidth: 320),
        child: Column(
          //      mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        labelText: loc.cloudStorageSearchBoxLabel,
                      ),
                      controller: _searchController,
                      onEditingComplete: _search,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.search),
                    onPressed: () => _search(),
                  ),
                ],
              ),
            ),
            task != null
                ? const CircularProgressIndicator()
                : searchResponse == null
                ? Container()
                : Expanded(
                    child: SearchResultListView(
                      response: searchResponse,
                      onTap: (entity) {
                        final source = FileSourceCloudStorage(
                          provider: widget.provider,
                          fileInfo: entity.toSimpleFileInfo(),
                          uuid: AppDataBloc.createUuid(),
                        );
                        Navigator.of(
                          context,
                        ).pop(CloudStorageSelectorLoadResult(source));
                      },
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Future<void> _search() => asyncRunTask(
    () async {
      final SearchResponse results;
      try {
        results = await widget.provider.reach(
          () => widget.provider.search(name: _searchController.text),
        );
      } on StorageSignInRequiredException {
        if (mounted) {
          widget.onSignInRefused();
        }
        return;
      }
      if (!mounted) {
        return;
      }
      _logger.fine('Got results:');
      for (final result in results.results) {
        _logger.fine('${result!.name} (${result.id}');
      }
      setState(() {
        _searchResponse = results;
      });
    },
  );
}

class SearchResultListView extends StatelessWidget {
  const SearchResultListView({
    super.key,
    required this.response,
    required this.onTap,
    this.provider,
  });

  final SearchResponse response;
  final void Function(CloudStorageEntity entity) onTap;
  final AuthPassCloudProvider? provider;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final length = response.results.length;
    return ListView.builder(
      itemBuilder: (context, itemId) {
        if (itemId >= length) {
          return ListTile(title: Text(loc.cloudStorageItemsInFolder(length)));
        }
        final entity = response.results[itemId]!;
        return ListTile(
          leading: Icon(
            entity.type == CloudStorageEntityType.file
                ? AppIcons.file
                : AppIcons.folder,
          ),
          title: Text(entity.name!),
          trailing: _createMenu(loc, entity),
          subtitle: entity.path == null ? null : Text(entity.path!),
          onTap: () => onTap(entity),
        );
      },
      itemCount: length + 1,
    );
  }

  Widget? _createMenu(AppLocalizations loc, CloudStorageEntity entity) {
    if (entity.type != CloudStorageEntityType.file) {
      return null;
    }
    final provider = this.provider;
    if (provider == null) {
      return null;
    }
    return PopupMenuButton<VoidCallback>(
      icon: const Icon(AppIcons.more),
      onSelected: (val) => val(),
      itemBuilder: (context) {
        return [
          PopupMenuItem(
            value: () async {
              await Navigator.of(context).push(
                ShareFileScreen.route(provider: provider, entity: entity),
              );
            },
            child: ListTile(
              leading: const Icon(AppIcons.share),
              title: Text(loc.authPassCloudShareFileActionLabel),
            ),
          ),
          PopupMenuItem(
            value: () async {
              await provider.delete(entity);
              // ignore: use_build_context_synchronously
              context.showSnackBar(loc.successfullyDeletedFileCloudStorage);
            },
            child: ListTile(
              leading: const Icon(AppIcons.deleteForever),
              title: Text(loc.deleteAction),
            ),
          ),
        ];
      },
    );
  }
}

abstract class CloudStorageSelectorConfig<
  T extends CloudStorageSelectorResult
> {}

class CloudStorageOpenConfig
    extends CloudStorageSelectorConfig<CloudStorageSelectorLoadResult> {}

class CloudStorageBrowserConfig
    extends CloudStorageSelectorConfig<CloudStorageSelectorSaveResult> {
  CloudStorageBrowserConfig({this.defaultFileName, this.isSave = true});
  final String? defaultFileName;
  final bool isSave;
}

class CloudStorageBrowser extends StatefulWidget {
  const CloudStorageBrowser({
    super.key,
    required this.provider,
    required this.config,
    required this.onFolderChanged,
    required this.onSignInRefused,
  });
  final CloudStorageProvider provider;
  final CloudStorageBrowserConfig config;

  /// The list shows another folder now.
  final void Function(CloudStorageEntity? folder) onFolderChanged;

  /// The storage no longer accepts the sign-in.
  final VoidCallback onSignInRefused;

  @override
  _CloudStorageBrowserState createState() => _CloudStorageBrowserState();
}

class _CloudStorageBrowserState extends State<CloudStorageBrowser>
    with FutureTaskStateMixin {
  /// Leads to the folder of [_response]. Only changes together with it, because
  /// saving uses this folder.
  List<CloudStorageEntity> _folderBreadcrumbs = const [];
  final TextEditingController _fileNameController = TextEditingController();
  SearchResponse? _response;

  @override
  void initState() {
    super.initState();
    _fileNameController.text =
        widget.config.defaultFileName ?? CharConstants.empty;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (task == null && _response == null) {
      _listFolder(_folderBreadcrumbs);
    }
  }

  /// Goes to the last folder of [breadcrumbs], or stays where it is if that
  /// doesn't work.
  Future<void> _listFolder(List<CloudStorageEntity> breadcrumbs) async {
    final loc = AppLocalizations.of(context);
    await asyncRunTask((progress) async {
      final SearchResponse response;
      try {
        response = await widget.provider.reach(
          () => widget.provider.list(parent: breadcrumbs.lastOrNull),
        );
      } on StorageSignInRequiredException {
        if (mounted) {
          widget.onSignInRefused();
        }
        return;
      }
      if (!mounted) {
        return;
      }
      widget.onFolderChanged(breadcrumbs.lastOrNull);
      setState(() {
        _folderBreadcrumbs = breadcrumbs;
        _response = response.rebuild(
          (b) => b.results
            ..where((c) => c!.type != CloudStorageEntityType.unknown)
            ..sort(_compare),
        );
      });
    }, label: loc.loading);
  }

  int _compare(CloudStorageEntity? a, CloudStorageEntity? b) {
    if (a!.type != b!.type) {
      return a.type!.index - b.type!.index;
    }
    return a.name!.toLowerCase().compareTo(b.name!.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final response = _response;
    final breadcrumbs = _folderBreadcrumbs;
    final isLoading = task != null;
    return Column(
      children: <Widget>[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextButton.icon(
                onPressed: isLoading ? null : () => _listFolder(const []),
                icon: const Icon(AppIcons.openFile),
                label: const Text(CharConstants.slash),
              ),
              for (final (index, folder) in breadcrumbs.indexed) ...[
                const Text(CharConstants.chevronRight),
                TextButton.icon(
                  icon: const Icon(AppIcons.openFile),
                  label: Text(folder.name!),
                  onPressed: isLoading
                      ? null
                      : () => _listFolder(breadcrumbs.sublist(0, index + 1)),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ProgressOverlay(
            task: task,
            child: task == null && response != null
                ? SearchResultListView(
                    response: response,
                    provider: widget.provider.takeAs(),
                    onTap: (item) {
                      _logger.fine('Tapped on $item');
                      if (item.type == CloudStorageEntityType.directory) {
                        _listFolder([...breadcrumbs, item]);
                      } else if (!widget.config.isSave) {
                        final source = FileSourceCloudStorage(
                          provider: widget.provider,
                          fileInfo: item.toSimpleFileInfo(),
                          uuid: AppDataBloc.createUuid(),
                        );
                        Navigator.of(
                          context,
                        ).pop(CloudStorageSelectorLoadResult(source));
                      }
                    },
                  )
                : const SizedBox.expand(),
          ),
        ),
        if (widget.config.isSave) ...[
          Material(
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        filled: true,
                      ),
                      controller: _fileNameController,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LinkButton(
                    icon: const Icon(AppIcons.save),
                    onPressed: isLoading
                        ? null
                        : () => Navigator.of(context).pop(
                            CloudStorageSelectorSaveResult(
                              breadcrumbs.lastOrNull,
                              _fileNameController.text,
                            ),
                          ),
                    child: Text(loc.saveButtonLabel),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
