import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/second_place_screen.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/platform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Follows creating a vault, and helps to decide where to keep it.
///
/// The vault is on this device by then, and this lies on top of it. So going
/// back is the same as keeping it only there.
class NewVaultPlaceScreen extends StatefulWidget {
  const NewVaultPlaceScreen({super.key, required this.progress});

  static Route<void> route(SetupProgress progress) => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/newVaultPlace'),
    builder: (_) => NewVaultPlaceScreen(progress: progress),
  );

  /// As it was after creating the vault.
  final SetupProgress progress;

  @override
  State<NewVaultPlaceScreen> createState() => _NewVaultPlaceScreenState();
}

class _NewVaultPlaceScreenState extends State<NewVaultPlaceScreen> {
  bool _isLeaving = false;

  /// For texts with "this phone", "this browser" or "this computer".
  @NonNls
  String get _device => AuthPassPlatform.isWeb ? 'browser' : thisDevice;

  @override
  void initState() {
    super.initState();
    unawaited(context.read<CloudStorageBloc>().loadAccounts());
    _count(OnboardingOutcome.seen);
  }

  void _count(OnboardingOutcome outcome) => context
      .read<Analytics>()
      .countOnboarding(widget.progress, OnboardingStep.newVaultPlace, outcome);

  /// The progress as it is now, or null once the vault is closed.
  SetupProgress? _progressOf(OpenedKdbxFiles vaults, AppData data) {
    final vault = vaults.values
        .where((vault) => vault.kdbxFile == widget.progress.vault.kdbxFile)
        .firstOrNull;
    return vault == null
        ? null
        : SetupProgress.of(vault, data, autofillOn: null);
  }

  /// Whoever keeps the vault only here doesn't wait for a link any more.
  void _forgetLink() => unawaited(
    context.read<AppDataBloc>().updateSetup(
      widget.progress.vault.fileSource.uuid,
      (b) => b.cloudLinkSentAt = null,
    ),
  );

  void _keepHere() {
    _count(OnboardingOutcome.later);
    _forgetLink();
    _isLeaving = true;
    Navigator.of(context).pop();
  }

  Future<void> _open(SecondPlaceStart start, OnboardingOutcome outcome) async {
    final progress = _progressOf(
      context.read<OpenedKdbxFiles>(),
      context.read<AppData>(),
    );
    // Another tap can arrive while the next page appears.
    if (progress == null || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _count(outcome);
    // This page stays below, to choose something else after going back.
    await Navigator.of(
      context,
    ).push(SecondPlaceScreen.route(progress, start: start));
    // In the next frame it leaves if the vault is in a second place. Locking
    // removes both pages.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) {
      return;
    }
    if (context.read<KdbxBloc>().secondPlaceSaves[progress.vault.kdbxFile] !=
        null) {
      // Still being saved there, so there is nothing to decide.
      _leave();
      return;
    }
    if (!_isLeaving && (ModalRoute.of(context)?.isCurrent ?? false)) {
      _count(OnboardingOutcome.seen);
    }
  }

  /// The question is answered once the vault is in a second place.
  void _leave() {
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) {
      _isLeaving = true;
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final storages = context.watch<CloudStorageBloc>().availableCloudStorage;
    final hasCloud =
        (context.watch<AuthPassCloudBloc>().featureFlags.authpassCloud ??
            false) &&
        storages.any((storage) => storage is AuthPassCloudProvider);
    final others = [
      for (final place in StoragePlace.of(context)) ...[
        // Adding another server needs no mention here.
        if (place.provider is! AuthPassCloudProvider &&
            !(place.adds && place.hasOthers)) ...[
          place.provider is WebDavProvider && !place.hasOwnName
              ? loc.openVaultWebDav
              : place.name(loc),
        ],
      ],
    ];
    final progress = _progressOf(
      context.watch<OpenedKdbxFiles>(),
      context.watch<AppData>(),
    );
    if ((progress?.done.contains(SetupTask.place) ?? false) &&
        (ModalRoute.isCurrentOf(context) ?? false)) {
      // Not while building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _leave();
        }
      });
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_isLeaving) {
          _count(OnboardingOutcome.back);
          _forgetLink();
        }
      },
      child: SetupScaffold(
        keyParts: (progress ?? widget.progress).keyParts,
        title: loc.newVaultPlaceTitle,
        lead: loc.newVaultPlaceLead,
        children: [
          if (hasCloud) ...[
            SetupChoice(
              key: const ValueKey('placeCloud'),
              icon: FileSourceIcon.authPass.iconData.widget(),
              title: loc.newVaultPlaceCloud(_device),
              subtitle: loc.newVaultPlaceCloudHint(_device),
              onTap: () =>
                  _open(SecondPlaceStart.cloud, OnboardingOutcome.cloud),
            ),
            const SizedBox(height: 8),
          ],
          SetupChoice(
            key: const ValueKey('placeHere'),
            icon: const Icon(AppIcons.localFile),
            title: loc.newVaultPlaceHere(_device),
            subtitle: loc.newVaultPlaceHereHint(_device),
            onTap: _keepHere,
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 8),
            SetupChoice(
              key: const ValueKey('placeOther'),
              icon: const Icon(AppIcons.cloud),
              title: loc.newVaultPlaceOther(_device),
              subtitle: others.join(', '), // NON-NLS
              onTap: () =>
                  _open(SecondPlaceStart.others, OnboardingOutcome.other),
            ),
          ],
        ],
      ),
    );
  }
}
