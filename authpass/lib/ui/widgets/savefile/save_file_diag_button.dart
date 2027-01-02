import 'dart:async';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/savefile/save_file.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SaveFileAsDialogButton extends StatelessWidget {
  const SaveFileAsDialogButton({
    required this.file,
    this.child,
    this.onSave,
    this.includeLocal = false,
  });

  final KdbxOpenedFile file;
  final Widget? child;
  final OnSave? onSave;
  final bool includeLocal;

  /// Lets somebody choose where else to save [file], but not in [without].
  static void show(
    BuildContext context, {
    required KdbxOpenedFile file,
    OnSave? onSave,
    bool includeLocal = false,
    CloudStorageProvider? without,
  }) {
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.3,
        maxChildSize: 0.6,
        expand: false,
        builder: (context, scrollController) {
          return Scrollbar(
            controller: scrollController,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _getItems(
                    context,
                    file: file,
                    onSave: onSave,
                    includeLocal: includeLocal,
                    without: without,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static List<Widget> _getItems(
    BuildContext context, {
    required KdbxOpenedFile file,
    required OnSave? onSave,
    required bool includeLocal,
    required CloudStorageProvider? without,
  }) {
    final loc = AppLocalizations.of(context);
    return [
      if (includeLocal)
        SaveFileAs(
          title: loc.saveAs,
          file: file,
          onSave: (fileFuture) {
            // The user can close the sheet before the file picker opens.
            if (context.mounted &&
                (ModalRoute.of(context)?.isCurrent ?? false)) {
              Navigator.of(context).pop();
            }
            onSave?.call(fileFuture);
          },
          icon: const Icon(AppIcons.localFile),
          subtitle: loc.saveAsEntryLocalFile,
        ),
      for (final place in StoragePlace.of(context)) ...[
        if (place.provider != without) ...[
          SaveFileAs(
            key: place.key,
            title: loc.saveAs,
            file: file,
            onSave: (saveFuture) {
              Navigator.of(context).pop();
              onSave?.call(saveFuture);
            },
            place: place,
          ),
        ],
      ],
    ];
  }

  void _show(BuildContext context) => show(
    context,
    file: file,
    onSave: onSave,
    includeLocal: includeLocal,
  );

  @override
  Widget build(BuildContext context) {
    if (child != null) {
      return TextButton(
        onPressed: () => _show(context),
        child: child!,
      );
    }
    return IconButton(
      icon: const Icon(AppIcons.more),
      onPressed: () => _show(context),
    );
  }
}
