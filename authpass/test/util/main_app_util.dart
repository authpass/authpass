import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:diac_client/diac_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import 'test_util.dart';

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Analytics extends Fake implements Analytics {
  @override
  final AnalyticsEvents events = _Events();

  @override
  final enabled = ValueNotifier<bool?>(false);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// AuthPass Cloud is not available, or somebody without mail is signed in.
class FakeMailCloud extends Fake
    with ChangeNotifier
    implements AuthPassCloudBloc {
  FakeMailCloud({bool available = false, bool signedIn = false})
    : featureFlags = FeatureFlags((b) => b.authpassCloud = available),
      _signedIn = signedIn;

  @override
  final FeatureFlags featureFlags;

  bool _signedIn;
  set signedIn(bool value) {
    _signedIn = value;
    notifyListeners();
  }

  @override
  Future<void> clearToken() async {
    if (offline) {
      throw StateError('offline');
    }
    signedIn = false;
  }

  @override
  TokenStatus get tokenStatus =>
      _signedIn ? TokenStatus.confirmed : TokenStatus.none;

  @override
  final BehaviorSubject<EmailMessageList> messageList = BehaviorSubject.seeded(
    const EmailMessageList(messages: [], hasMore: false, nextPageToken: null),
  );

  @override
  final ReloadableValueStream<MailboxList> mailboxList = LazyBehaviorSubject(
    () async => const MailboxList(mailboxes: []),
  ).streamReloadable();

  bool offline = false;
  int loads = 0;

  @override
  Future<EmailMessageList> loadMessageListMore({bool reload = false}) async {
    loads++;
    if (offline) {
      throw StateError('offline');
    }
    const none = EmailMessageList(
      messages: [],
      hasMore: false,
      nextPageToken: null,
    );
    messageList.add(none);
    return none;
  }

  @override
  final BehaviorSubject<CloudStatus?> cloudStatus =
      BehaviorSubject<CloudStatus?>();
}

class _Deps extends Fake implements Deps {
  _Deps(this.kdbxBloc, this.analytics);

  @override
  final KdbxBloc kdbxBloc;

  @override
  final Analytics analytics;
}

class _CloudStorage extends Fake implements CloudStorageBloc {
  @override
  final Set<CloudStorageProvider> availableCloudStorage = {};

  @override
  CloudStorageProvider? providerById(String? id) => null;
}

/// There are no announcements.
class _Diac extends Fake implements DiacBloc {
  @override
  Stream<Never> messageForLabel(String label) => const Stream.empty();
}

/// Shows the list and the entry of the files which are open in [bloc], or
/// [home] instead.
Future<void> pumpMainApp(
  WidgetTester tester,
  KdbxBloc bloc, {
  ThemeData? theme,
  Widget? home,
  AppData? appData,
  Locale? locale,
  TextScaler? textScaler,
  FakeMailCloud? cloud,
}) async {
  await initializeDateFormatting('en');
  cloud ??= FakeMailCloud();
  final analytics = _Analytics();
  addTearDown(cloud.cloudStatus.close);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
        Provider<Deps>.value(value: _Deps(bloc, analytics)),
        Provider<CloudStorageBloc>.value(value: _CloudStorage()),
        Provider<Analytics>.value(value: analytics),
        Provider<AppData>.value(
          // There is no cache for them.
          value: appData ?? AppData((b) => b.fetchWebsiteIcons = false),
        ),
        Provider<AppDataBloc>.value(value: bloc.appDataBloc),
        Provider<KdbxBloc>.value(value: bloc),
        Provider<OpenedKdbxFiles>.value(value: bloc.openedFiles),
        ChangeNotifierProvider<AuthPassCloudBloc>.value(value: cloud),
        Provider.value(value: CommonFields(AppLocalizationsEn())),
        Provider.value(value: FormatUtils(locale: 'en')),
        Provider<DiacBloc>.value(value: _Diac()),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home ?? MainAppScaffold(),
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
