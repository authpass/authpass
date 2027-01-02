import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/bloc/deps.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/unknown_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:diac_client/diac_client.dart';
import 'package:enough_mail/enough_mail.dart' show MimeMessage;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openapi_base/openapi_base.dart' show ApiUuid;
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';

import 'kdbx4_upgrade_util.dart';
import 'memory_cloud_helper.dart';
import 'no_accounts_util.dart';
import 'test_util.dart';

class _Events extends Fake implements AnalyticsEvents {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeAnalytics extends Fake implements Analytics {
  FakeAnalytics({bool? enabled = false}) : enabled = ValueNotifier(enabled);

  @override
  final AnalyticsEvents events = _Events();

  @override
  final ValueNotifier<bool?> enabled;

  final onboarding = <(OnboardingStep, OnboardingOutcome)>[];
  final checks = <(OnboardingCheck, String)>[];
  final cloudVaults = <CloudVaultsFound>[];

  @override
  void trackCloudVaults(CloudVaultsFound found) => cloudVaults.add(found);

  @override
  void trackOnboardingCheck(
    OnboardingCheck check,
    Iterable<OnboardingStep> done,
  ) => checks.add((check, done.map((step) => step.name).join(' ')));

  @override
  Future<void> setEnabled(bool value) async => enabled.value = value;

  @override
  void trackOnboarding(OnboardingStep step, OnboardingOutcome outcome) =>
      onboarding.add((step, outcome));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// AuthPass Cloud is not available, or somebody is signed in, who has no mail
/// until [receive].
class FakeMailCloud extends Fake
    with ChangeNotifier
    implements AuthPassCloudBloc {
  FakeMailCloud({bool available = false, bool signedIn = false})
    : featureFlags = FeatureFlags(
        (b) => b
          ..authpassCloud = available
          ..authpassCloudUri = 'https://cloud.example.com/',
      ),
      _signedIn = signedIn;

  @override
  final FeatureFlags featureFlags;

  @override
  String? pendingEmail;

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
  Future<String?> loadAccountEmail() async => 'alex@example.com';

  @override
  CloudAccount? get account => null;

  @override
  Future<CloudAccount?> reloadAccount() async => account;

  @override
  bool hasOwnMailAddress = false;

  /// What somebody signed in with before.
  String? lastEmail;

  @override
  Future<String?> loadLastEmail() async => lastEmail;

  @override
  Future<void> forgetLastEmail() async => lastEmail = null;

  @override
  TokenStatus get tokenStatus =>
      _signedIn ? TokenStatus.confirmed : TokenStatus.none;

  @override
  Object? get signInMarker => _signedIn ? this : null;

  @override
  DateTime? get tokenCreatedAt => null;

  /// Null like a server which only sends links.
  @override
  WaitingCloudCode? waitingCode;

  final _linkHandlers = <bool Function(CloudSignInLink link)>[];

  @override
  void addLinkHandler(bool Function(CloudSignInLink link) handler) =>
      _linkHandlers.add(handler);

  @override
  void removeLinkHandler(bool Function(CloudSignInLink link) handler) =>
      _linkHandlers.remove(handler);

  @override
  bool handOver(CloudSignInLink link) =>
      _linkHandlers.reversed.toList().any((handler) => handler(link));

  @override
  final BehaviorSubject<EmailMessageList> messageList = BehaviorSubject.seeded(
    const EmailMessageList(messages: [], hasMore: false, nextPageToken: null),
  );

  /// The addresses which the server has.
  final List<Mailbox> mailboxes = [];

  /// The mail which the server has, the newest first.
  final List<EmailMessage> mails = [];

  /// What the mails contain, by their id.
  final Map<ApiUuid, String> texts = {};

  /// What the server was told to do.
  final List<String> told = [];

  /// Set to let the addresses wait.
  Completer<void>? slowAddresses;

  late final _mailboxList = LazyBehaviorSubject(() async {
    await slowAddresses?.future;
    _checkOnline();
    return MailboxList(mailboxes: mailboxes.toList());
  });

  @override
  ReloadableValueStream<MailboxList> get mailboxList =>
      _mailboxList.streamReloadable();

  /// How much mail the server says is new.
  int unread = 0;

  @override
  Future<void> refreshAccount() async {
    if (!offline) {
      cloudStatus.add(
        CloudStatus(lastFetched: DateTime(2026), messagesUnread: unread),
      );
    }
    try {
      await _mailboxList.reload();
    } catch (_) {
      // The stream has it.
    }
  }

  bool offline = false;
  int loads = 0;

  /// What is on the next page.
  final older = <EmailMessage>[];

  /// Set to let the next page wait.
  Completer<void>? slow;

  void _checkOnline() {
    if (offline) {
      throw StateError('offline');
    }
  }

  Mailbox addMailbox(String label, {String entryUuid = '', bool off = false}) {
    final mailbox = Mailbox(
      id: ApiUuid.secure(),
      address: 'x${mailboxes.length}@example.com',
      label: label,
      entryUuid: entryUuid,
      createdAt: DateTime.utc(2026),
      isDisabled: off,
    );
    mailboxes.add(mailbox);
    return mailbox;
  }

  /// Something arrives at the server. The app doesn't know that yet.
  EmailMessage receive(
    Mailbox mailbox,
    String subject, {
    required DateTime at,
    String text = 'Hello',
    String from = 'someone@example.org',
    String type = 'text/plain',
    bool isRead = false,
  }) {
    final message = EmailMessage(
      id: ApiUuid.secure(),
      subject: subject,
      sender: from,
      mailboxEntryUuid: mailbox.id,
      createdAt: at,
      size: text.length,
      isRead: isRead,
    );
    mails
      ..add(message)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    texts[message.id] =
        'From: $from\r\nSubject: $subject\r\n'
        'Content-Type: $type; charset=utf-8\r\n\r\n$text';
    return message;
  }

  void _replaceMail(EmailMessage message, {bool? isRead}) {
    mails.removeWhere((other) => other.id == message.id);
    if (isRead != null) {
      mails
        ..add(
          EmailMessage(
            id: message.id,
            subject: message.subject,
            sender: message.sender,
            mailboxEntryUuid: message.mailboxEntryUuid,
            createdAt: message.createdAt,
            size: message.size,
            isRead: isRead,
          ),
        )
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    _show();
  }

  void _show() => messageList.add(
    EmailMessageList(
      messages: mails.toList(),
      hasMore: older.isNotEmpty,
      nextPageToken: null,
    ),
  );

  @override
  Future<EmailMessageList> refreshMessageList() async {
    loads++;
    _checkOnline();
    _show();
    return messageList.value;
  }

  @override
  Future<EmailMessageList> reloadMessageList() => refreshMessageList();

  @override
  Future<LoadedMail> loadMail(EmailMessage message) async {
    _checkOnline();
    final mime = MimeMessage.parseFromText(texts[message.id]!);
    return (
      mime: mime,
      content: MailContent.read(mime, subject: message.subject),
    );
  }

  @override
  Future<void> markMail(EmailMessage message, {required bool isRead}) async {
    _checkOnline();
    told.add('${isRead ? 'read' : 'unread'} ${message.subject}');
    _replaceMail(message, isRead: isRead);
  }

  @override
  Future<void> forwardMail(EmailMessage message) async {
    _checkOnline();
    told.add('forward ${message.subject}');
  }

  @override
  void hideMail(EmailMessage message) => _replaceMail(message);

  @override
  void restoreMail(EmailMessage message) =>
      _replaceMail(message, isRead: message.isRead);

  @override
  Future<void> deleteMail(EmailMessage message) async {
    if (offline) {
      restoreMail(message);
    }
    _checkOnline();
    told.add('delete ${message.subject}');
  }

  @override
  Future<String?> createMailbox({
    String label = '',
    String entryUuid = '',
  }) async {
    _checkOnline();
    final mailbox = addMailbox(label, entryUuid: entryUuid);
    await _mailboxList.reload();
    return mailbox.address;
  }

  @override
  Future<void> updateMailbox(Mailbox mailbox, {bool? isDisabled}) async {
    _checkOnline();
    told.add('${isDisabled! ? 'off' : 'on'} ${mailbox.address}');
    mailboxes[mailboxes.indexOf(mailbox)] = Mailbox(
      id: mailbox.id,
      address: mailbox.address,
      label: mailbox.label,
      entryUuid: mailbox.entryUuid,
      createdAt: mailbox.createdAt,
      isDisabled: isDisabled,
    );
    await _mailboxList.reload();
  }

  @override
  Future<void> deleteMailbox(Mailbox mailbox) async {
    _checkOnline();
    told.add('delete ${mailbox.address}');
    mailboxes.remove(mailbox);
    mails.removeWhere((mail) => mail.mailboxEntryUuid == mailbox.id);
    _show();
    await _mailboxList.reload();
  }

  @override
  Future<EmailMessageList> loadMessageListMore() async {
    _checkOnline();
    await slow?.future;
    mails.addAll(older);
    older.clear();
    _show();
    return messageList.value;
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

class _CloudStorage extends Fake
    with NoStorageAccounts
    implements CloudStorageBloc {
  _CloudStorage(this.availableCloudStorage);

  @override
  final Set<CloudStorageProvider> availableCloudStorage;

  @override
  CloudStorageProvider? providerById(String? id) =>
      availableCloudStorage.where((storage) => storage.id == id).firstOrNull;

  @override
  CloudStorageProvider storageOfVault(String id) =>
      providerById(id) ??
      UnknownStorageProvider(
        id: id,
        helper: MemoryCloudHelper(),
        similar: providerById(CloudStorageProvider.typeOf(id)),
      );
}

/// There are no announcements.
class _Diac extends Fake implements DiacBloc {
  @override
  Stream<Never> messageForLabel(String label) => const Stream.empty();
}

/// Shows the list and the entry of the files which are open in [bloc], or
/// [home] instead. Uses [clouds] if it is set, and otherwise only [storages].
Future<void> pumpMainApp(
  WidgetTester tester,
  KdbxBloc bloc, {
  ThemeData? theme,
  Widget? home,
  AppData? appData,
  Locale? locale,
  TextScaler? textScaler,
  FakeMailCloud? cloud,
  FakeAnalytics? analytics,
  bool liveAppData = false,
  Set<CloudStorageProvider> storages = const {},
  CloudStorageBloc? clouds,
  Widget Function(Widget child)? wrapApp,
}) async {
  await initializeDateFormatting('en');
  cloud ??= FakeMailCloud();
  analytics ??= FakeAnalytics();
  addTearDown(cloud.cloudStatus.close);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<Env>.value(value: TestEnv(EnvSecretsFake(null))),
        Provider<Deps>.value(value: _Deps(bloc, analytics)),
        if (clouds != null) ...[
          // Like in the app.
          StreamProvider<CloudStorageBloc>(
            create: (_) => clouds.accountsChanged.map((_) => clouds),
            updateShouldNotify: (_, _) => true,
            initialData: clouds,
          ),
        ] else ...[
          Provider<CloudStorageBloc>.value(value: _CloudStorage(storages)),
        ],
        Provider<Analytics>.value(value: analytics),
        if (liveAppData) ...[
          ValueListenableProvider<AppData>.value(
            value: (bloc.appDataBloc as FakeAppDataBloc).changes,
          ),
        ] else ...[
          Provider<AppData>.value(
            // There is no cache for them.
            value: appData ?? AppData((b) => b.fetchWebsiteIcons = false),
          ),
        ],
        Provider<AppDataBloc>.value(value: bloc.appDataBloc),
        Provider<KdbxBloc>.value(value: bloc),
        StreamProvider<OpenedKdbxFiles>.value(
          value: bloc.openedFilesChanged,
          initialData: bloc.openedFiles,
        ),
        ChangeNotifierProvider<AuthPassCloudBloc>.value(value: cloud),
        Provider.value(value: CommonFields(AppLocalizationsEn())),
        Provider.value(value: FormatUtils(locale: 'en')),
        Provider<DiacBloc>.value(value: _Diac()),
      ],
      child: (wrapApp ?? (app) => app)(
        MaterialApp(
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
    ),
  );
  await tester.pumpAndSettle();
}
