import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/storage_place.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'kdbx4_upgrade_util.dart';
import 'setup_util.dart';

/// Where somebody chooses a storage, and then a vault.
class StoragePlaces extends StatelessWidget {
  const StoragePlaces({super.key, required this.onChosen});

  final ValueChanged<CloudStorageSelectorLoadResult?> onChosen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      body: Column(
        children: [
          for (final place in StoragePlace.of(context)) ...[
            TextButton(
              onPressed: () async => onChosen(
                await place.choose(context, CloudStorageOpenConfig()),
              ),
              child: Text(place.name(loc)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the [screen] with everything which the storages need, on a large page.
Future<void> pumpWithStorages(
  WidgetTester tester, {
  required Env env,
  required Analytics analytics,
  required CloudStorageBloc clouds,
  required SetupBloc vaults,
  required FakeAppDataBloc appData,
  required Widget screen,
  List<SingleChildWidget> providers = const [],
}) async {
  tester.view
    ..physicalSize = const Size(1000, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<Env>.value(value: env),
        Provider<Analytics>.value(value: analytics),
        Provider<KdbxBloc>.value(value: vaults),
        Provider<AppDataBloc>.value(value: appData),
        ValueListenableProvider<AppData>.value(value: appData.changes),
        StreamProvider<CloudStorageBloc>(
          create: (_) => clouds.accountsChanged.map((_) => clouds),
          updateShouldNotify: (_, _) => true,
          initialData: clouds,
        ),
        ...providers,
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
}
