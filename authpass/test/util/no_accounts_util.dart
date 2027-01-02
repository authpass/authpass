import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'kdbx4_upgrade_util.dart';
import 'setup_util.dart';
import 'test_util.dart';
import 'test_util.mocks.dart';

/// What the list of files of a storage needs.
List<SingleChildWidget> storageSelectorProviders() => [
  Provider<Analytics>.value(value: MockAnalytics() as Analytics),
  Provider<CloudStorageBloc>.value(value: FakeCloudStorage({})),
  Provider<AppDataBloc>.value(value: FakeAppDataBloc()),
  Provider<KdbxBloc>.value(value: MockKdbxBloc()),
];

/// Nobody added a server yet, so each storage is in the lists once.
mixin NoStorageAccounts on Fake implements CloudStorageBloc {
  @override
  bool canChangeAddress(CloudStorageProvider provider) => false;

  @override
  void signInChanged() {}

  @override
  StorageAccount? accountById(String id) => null;

  @override
  Future<void> loadAccounts() async {}

  @override
  void enteredAccount(String id) {}

  @override
  Future<void> leftAccount(
    String id, {
    required Future<Set<String>> Function() used,
  }) async {}

  @override
  List<CloudStorageProvider> accountsOf(
    CloudStorageProvider kind, {
    required Set<String> used,
  }) => [
    if (kind is! CloudStorageWithAccounts) ...[
      kind,
    ],
  ];

  @override
  bool canAdd(CloudStorageProvider kind, {required Set<String> used}) =>
      kind is CloudStorageWithAccounts;
}
