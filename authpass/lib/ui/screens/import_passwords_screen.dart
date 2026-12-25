import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/import/csv_table.dart';
import 'package:authpass/import/password_export.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/widgets/pick_file.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('import_passwords_screen');

/// A file with passwords which the user has chosen and looked at.
typedef PasswordImport = ({String fileName, PasswordExport export});

/// Lets the user choose a file, and then create a vault with what is in it.
Future<void> importIntoNewVault(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final import = await navigator.push(ImportPasswordsScreen.route());
  if (import != null && navigator.mounted) {
    await navigator.push(CreateFile.route(import: import));
  }
}

/// Reads the CSV file of another password manager, and shows what is in it.
/// Closes with the [PasswordImport], but does not import anything itself.
class ImportPasswordsScreen extends StatefulWidget {
  const ImportPasswordsScreen({super.key});

  static Route<PasswordImport> route() => MaterialPageRoute(
    settings: const RouteSettings(name: '/importPasswords'),
    builder: (context) => const ImportPasswordsScreen(),
  );

  @override
  State<ImportPasswordsScreen> createState() => _ImportPasswordsScreenState();
}

class _ImportPasswordsScreenState extends State<ImportPasswordsScreen> {
  PasswordImport? _import;
  String? _error;
  bool _isPicking = false;
  AndroidCredentialLock? _lock;

  /// Only opening the file picker does not change it.
  int? _pickerEpoch;

  @override
  void initState() {
    super.initState();
    _lock = context.read<AndroidCredentialLock?>()?..addListener(_reset);
    _pickerEpoch = _lock?.pickerEpoch;
  }

  @override
  void dispose() {
    _lock?.removeListener(_reset);
    super.dispose();
  }

  /// The names of the entries must not be visible after a lock.
  void _reset() {
    if (_pickerEpoch == _lock?.pickerEpoch) {
      return;
    }
    _pickerEpoch = _lock?.pickerEpoch;
    setState(() {
      _import = null;
      _error = null;
    });
  }

  Future<void> _pick() async {
    if (_isPicking) {
      return;
    }
    final loc = AppLocalizations.of(context);
    setState(() => _isPicking = true);
    PasswordImport? import;
    String? error;
    try {
      final picked = await pickFileOnce(context);
      if (picked == null) {
        return;
      }
      import = (
        fileName: picked.name,
        export: PasswordExport.of(CsvTable.decode(picked.bytes)),
      );
    } on CsvException catch (e) {
      _logger.info('Unable to import a file. $e');
      error = switch (e.problem) {
        CsvProblem.notText => loc.importPasswordsErrorNotText,
        CsvProblem.empty => loc.importPasswordsErrorEmpty,
        CsvProblem.malformed => loc.importPasswordsErrorLine(e.line!),
      };
    } on UnknownColumnsException {
      error = loc.importPasswordsErrorColumns;
    } catch (e) {
      // The message can have content of the file, or where it is.
      _logger.warning('Unable to read a file to import: ${e.runtimeType}');
      error = loc.importPasswordsErrorRead;
    } finally {
      if (mounted) {
        setState(() {
          _isPicking = false;
          if (import != null || error != null) {
            _import = import;
            _error = error;
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final import = _import;
    return Scaffold(
      appBar: AppBar(title: Text(loc.importPasswordsTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: import == null
                ? _Start(error: _error, onPick: _isPicking ? null : _pick)
                : _Review(
                    import: import,
                    onPick: _isPicking ? null : _pick,
                    onContinue: () => Navigator.of(context).pop(import),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Start extends StatelessWidget {
  const _Start({required this.error, required this.onPick});

  final String? error;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            loc.importPasswordsIntro,
            style: theme.textTheme.titleMedium,
          ),
          Text(
            loc.importPasswordsSources(
              [
                for (final source in ExportSource.values) ...[
                  ?source.displayName,
                ],
              ].join(', '), // NON-NLS
            ),
          ),
          _Note(
            icon: AppIcons.unprotect,
            text: loc.importPasswordsUnencrypted,
          ),
          if (error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: _Note(
                icon: AppIcons.error,
                text: error,
                color: theme.colorScheme.error,
              ),
            ),
          ],
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: PrimaryButton(
              large: false,
              onPressed: onPick,
              child: Text(loc.importPasswordsChoose),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      Icon(
        icon,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      Expanded(
        child: Text(text, style: TextStyle(color: color)),
      ),
    ],
  );
}

/// Shows everything but passwords and other secrets.
class _Review extends StatelessWidget {
  const _Review({
    required this.import,
    required this.onPick,
    required this.onContinue,
  });

  final PasswordImport import;
  final VoidCallback? onPick;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final PasswordExport(:entries, :source, :unreadableCodes) = import.export;
    final codes = entries.where((entry) => entry.oneTimeCode != null).length;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                sliver: SliverList.list(
                  children: [
                    Text(
                      loc.importPasswordsFound(entries.length),
                      style: theme.textTheme.titleLarge,
                    ),
                    Text(
                      [
                        source.displayName ?? import.fileName,
                        if (codes > 0) ...[
                          loc.importPasswordsCodes(codes),
                        ],
                      ].join(' · '), // NON-NLS
                    ),
                    const SizedBox(height: 16),
                    if (unreadableCodes > 0) ...[
                      _Note(
                        icon: AppIcons.warning,
                        text: loc.importPasswordsUnreadableCodes(
                          unreadableCodes,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _Note(
                      icon: AppIcons.info,
                      text: loc.importPasswordsNotInFile,
                    ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final details = [
                    if (entry.username.isNotEmpty) ...[
                      entry.username,
                    ],
                    if (entry.folder.isNotEmpty) ...[
                      entry.folder.join(' › '), // NON-NLS
                    ],
                  ].join(' · '); // NON-NLS
                  return ListTile(
                    title: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: details.isEmpty
                        ? null
                        : Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                  );
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            overflowDirection: VerticalDirection.up,
            spacing: 8,
            overflowSpacing: 8,
            children: [
              TextButton(
                onPressed: onPick,
                child: Text(loc.importPasswordsChooseOther),
              ),
              PrimaryButton(
                large: false,
                onPressed: onContinue,
                child: Text(loc.importPasswordsContinue),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
