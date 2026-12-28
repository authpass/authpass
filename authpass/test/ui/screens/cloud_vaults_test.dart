import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_sign_in.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/open_vault_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../util/main_app_util.dart';
import '../../util/setup_util.dart';
import '../../util/test_util.dart';

const _email = 'alex@example.com';

class _Account extends FakeMailCloud {
  _Account({required super.signedIn}) : super(available: true);

  String? email = _email;
  bool signOutFails = false;

  /// The address waits for this.
  Future<void>? emailDelay;

  @override
  Future<String?> loadAccountEmail() async {
    await emailDelay;
    return email ?? (throw StateError('synthetic'));
  }

  @override
  Future<void> clearToken() async {
    if (signOutFails) {
      throw StateError('synthetic');
    }
    signedIn = false;
  }
}

class _Cloud extends AuthPassCloudProvider {
  _Cloud(_Account account) : super(helper: CloudStorageHelperMock()) {
    authPassCloudBloc = account;
  }

  List<FileInfo> vaults = [];
  Object? error;

  /// The next answers wait for this.
  Future<void>? delay;
  int loads = 0;

  void add(String name, DateTime changedAt) => vaults.add(
    FileInfo(
      fileToken: 'synthetic ${vaults.length}',
      versionToken: 'synthetic',
      name: name,
      createdAt: changedAt,
      updatedAt: changedAt,
      size: 1,
      readOnly: false,
    ),
  );

  @override
  Future<List<FileInfo>> listVaults() async {
    loads++;
    final answer = vaults.toList();
    await delay;
    if (error case final error?) {
      throw error;
    }
    return answer;
  }

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async =>
      SearchResponse(
        (b) => b
          ..hasMore = false
          ..results.addAll(vaults.map((vault) => vault.toCloudStorageEntity())),
      );

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async =>
      throw StorageUnreachableException(displayName, 'synthetic');
}

void main() {
  final loc = AppLocalizationsEn();
  final now = DateTime(2026, 5, 4, 15);

  late _Account account;
  late _Cloud cloud;
  late FakeAnalytics analytics;

  void signIn({required bool isSignedIn}) {
    account = _Account(signedIn: isSignedIn);
    cloud = _Cloud(account);
  }

  setUp(() => signIn(isSignedIn: true));

  Future<void> settle(WidgetTester tester) async {
    // The circles turn for ever.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    analytics = FakeAnalytics();
    final bloc = (await tester.runAsync(SetupBloc.create))!;
    await pumpMainApp(
      tester,
      bloc,
      cloud: account,
      analytics: analytics,
      storages: {cloud},
      home: const OpenVaultScreen(),
    );
    await tester.tap(find.text('AuthPass Cloud'));
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.byIcon(AppIcons.more));
    await settle(tester);
    await tapText(tester, action);
  }

  void testAt(String description, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        description,
        (tester) => withClock(Clock.fixed(now), () => body(tester)),
      );

  testAt('the only vault opens right after signing in', (tester) async {
    signIn(isSignedIn: false);
    cloud.add('Personal.kdbx', now);
    await show(tester);
    expect(find.byType(CloudSignIn), findsOneWidget);
    expect(cloud.loads, 0);

    account.signedIn = true;
    await settle(tester);
    expect(find.byType(CredentialsScreen), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(analytics.cloudVaults, [CloudVaultsFound.one]);

    // Going back leads to everything else, and not to the vault again.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(CredentialsScreen), findsNothing);
    expect(find.text('Your vault'), findsOneWidget);
    expect(find.text(_email), findsOneWidget);
    await tapText(tester, 'Personal');
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('several are a list which says when they changed', (tester) async {
    cloud
      ..add('Personal.kdbx', DateTime(2026, 5, 4, 14))
      ..add('Garden club.kdbx', DateTime(2026, 5, 3, 23))
      ..add('Old v1.2', DateTime(2026, 3, 3));
    await show(tester);
    expect(find.text('Which vault?'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Changed today, 2:00 PM'), findsOneWidget);
    expect(find.text('Changed yesterday'), findsOneWidget);
    expect(find.text('Old v1.2'), findsOneWidget);
    expect(find.text('Changed on Mar 3, 2026'), findsOneWidget);
    expect(analytics.cloudVaults, [CloudVaultsFound.several]);

    await tapText(tester, 'Garden club');
    expect(find.byType(CredentialsScreen), findsOneWidget);
    expect(find.text('Garden club'), findsOneWidget);
  });

  testAt('without a vault, the address is probably wrong', (tester) async {
    await show(tester);
    expect(find.text(loc.cloudVaultsNoneTitle), findsOneWidget);
    expect(find.textContaining(_email), findsOneWidget);
    expect(analytics.cloudVaults, [CloudVaultsFound.none]);

    await tapText(tester, loc.cloudVaultsOtherAddress);
    expect(account.tokenStatus, TokenStatus.none);
    expect(find.byType(CloudSignIn), findsOneWidget);

    cloud.add('Personal.kdbx', now);
    account.signedIn = true;
    await settle(tester);
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('a vault can be created there', (tester) async {
    account.email = null;
    await show(tester);
    expect(find.text(loc.cloudVaultsNoneUnknown), findsOneWidget);
    await tapText(tester, loc.cloudVaultsCreate);
    final target = tester.widget<CreateFile>(find.byType(CreateFile)).target;
    expect(target?.provider, cloud);
  });

  testAt('says it if signing out fails', (tester) async {
    account.signOutFails = true;
    await show(tester);
    await tapText(tester, loc.cloudVaultsOtherAddress);
    expect(find.text(loc.signOutFailedTitle), findsOneWidget);
    await tapText(tester, 'OK');
    expect(find.text(loc.cloudVaultsNoneTitle), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testAt('without a connection, it can be tried again', (tester) async {
    cloud.error = StorageUnreachableException('AuthPass Cloud', 'synthetic');
    await show(tester);
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    expect(find.text(loc.noConnectionText('AuthPass Cloud')), findsOneWidget);
    expect(analytics.cloudVaults, [CloudVaultsFound.failed]);

    cloud.error = StateError('synthetic');
    await tapText(tester, loc.placeTryAgain);
    expect(find.text(loc.cloudVaultsFailed), findsOneWidget);
    expect(find.textContaining('synthetic'), findsNothing);

    cloud
      ..error = null
      ..add('Personal.kdbx', now);
    await tapText(tester, loc.placeTryAgain);
    expect(find.byType(CredentialsScreen), findsOneWidget);
  });

  testAt('asks to sign in if the server refuses the old one', (tester) async {
    cloud.error = CloudSignInRequiredException();
    await show(tester);
    expect(account.tokenStatus, TokenStatus.none);
    expect(find.byType(CloudSignIn), findsOneWidget);
    expect(find.text(loc.cloudEmailTitle), findsOneWidget);
    expect(analytics.cloudVaults, isEmpty);
  });

  testAt('somebody who left meanwhile does not get a vault', (tester) async {
    final answer = Completer<void>();
    cloud
      ..delay = answer.future
      ..add('Personal.kdbx', now);
    await show(tester);
    expect(find.text(loc.cloudVaultsLoading), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    answer.complete();
    await settle(tester);
    expect(find.byType(CredentialsScreen), findsNothing);
    expect(find.byType(OpenVaultScreen), findsOneWidget);
  });

  testAt('the list for sharing and deleting is in the menu', (tester) async {
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now);
    await show(tester);
    await choose(tester, loc.cloudVaultsManage);
    expect(find.byType(CloudStorageSelector), findsOneWidget);
    cloud.vaults.removeLast();
    await tester.binding.handlePopRoute();
    await settle(tester);
    // The rest doesn't open by itself.
    expect(find.byType(CredentialsScreen), findsNothing);
    expect(find.text('Garden club'), findsNothing);
    expect(find.text('Personal'), findsOneWidget);
    expect(analytics.cloudVaults, [CloudVaultsFound.several]);

    // Somebody can sign in as somebody else there, so nothing stays.
    final answer = Completer<void>();
    cloud.delay = answer.future;
    await choose(tester, loc.cloudVaultsManage);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text(loc.cloudVaultsLoading), findsOneWidget);
    expect(find.text('Personal'), findsNothing);
    expect(find.text(_email), findsNothing);
    answer.complete();
    await settle(tester);
    expect(find.text('Personal'), findsOneWidget);

    await choose(tester, loc.cloudVaultsManage);
    account.signedIn = false;
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(CloudSignIn), findsOneWidget);
  });

  testAt('says it if the list cannot be loaded again', (tester) async {
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now);
    await show(tester);
    await choose(tester, loc.cloudVaultsManage);
    cloud.error = StorageUnreachableException('AuthPass Cloud', 'synthetic');
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(cloud.loads, 2);
    expect(find.text('Garden club'), findsNothing);
    expect(find.text(loc.noConnectionTitle), findsOneWidget);
    // Only the first time counts.
    expect(analytics.cloudVaults, [CloudVaultsFound.several]);

    await choose(tester, loc.cloudVaultsOtherAddress);
    expect(account.tokenStatus, TokenStatus.none);
    expect(find.byType(CloudSignIn), findsOneWidget);
  });

  testAt('a shared vault needs no account', (tester) async {
    signIn(isSignedIn: false);
    await show(tester);
    expect(find.byType(CloudSignIn), findsOneWidget);
    await tapText(tester, loc.cloudVaultsShared);
    expect(find.byType(ShareCodeInputDialog), findsOneWidget);
  });

  testAt('another vault can be created from the menu', (tester) async {
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now);
    await show(tester);
    await choose(tester, loc.cloudVaultsCreate);
    expect(find.byType(CreateFile), findsOneWidget);
  });

  testAt('the address does not hold up the vaults', (tester) async {
    account.emailDelay = Completer<void>().future;
    cloud
      ..add('Personal.kdbx', now)
      ..add('Garden club.kdbx', now);
    await show(tester);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text(_email), findsNothing);
  });

  testAt('a vault keeps its id, so there is only one copy of it', (
    tester,
  ) async {
    cloud.add('Personal.kdbx', now);
    FileSource opened() => tester
        .widget<CredentialsScreen>(find.byType(CredentialsScreen))
        .kdbxFilePath;
    await show(tester);
    final first = opened();
    await tester.binding.handlePopRoute();
    await settle(tester);
    await choose(tester, loc.cloudVaultsManage);
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tapText(tester, 'Personal');
    expect(opened(), isNot(same(first)));
    expect(opened().uuid, first.uuid);
    expect(first.uuid, isNot(contains('synthetic')));
  });
}
