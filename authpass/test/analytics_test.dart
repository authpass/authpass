import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/analytics_device.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/env/development.dart';
import 'package:authpass/env/env.dart';
import 'package:authpass/env/fdroid.dart';
import 'package:authpass/env/web.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/settings/security_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final info = AppInfo(
  (b) => b
    ..packageName = 'example'
    ..appName = 'AuthPass'
    ..version = '1.9.14'
    ..buildNumber = 2385,
);

class _Release extends EnvAppBase {
  _Release([super.type = EnvType.production]);

  @override
  EnvSecrets get secrets => EnvSecrets.nullSecrets.copyWith(
    analyticsMatomo: (siteId: '2', url: 'https://stats.invalid/matomo.php'),
  );

  @override
  Future<AppInfo> getAppInfo() async => info;
}

class _Preference implements AnalyticsPreference {
  bool enabled = true;
  bool failNext = false;
  final writes = <bool>[];
  Completer<void>? gate;
  Completer<bool>? readGate;
  int generation = 1;

  @override
  Future<String?> visitorId({bool create = false}) async {
    if (!await isEnabled()) {
      return null;
    }
    return generation.toRadixString(16).padLeft(16, '0');
  }

  @override
  Future<bool> isEnabled() async => readGate?.future ?? enabled;

  @override
  Future<void> save(bool value) async {
    writes.add(value);
    await gate?.future;
    if (failNext) {
      failNext = false;
      throw StateError('disk full');
    }
    if (!value) {
      generation++;
    }
    enabled = value;
  }
}

void main() {
  final hits = <http.Request>[];
  late _Preference preference;
  Analytics create({
    Env? env,
    Future<bool> Function()? lab,
    AnalyticsPreference? store,
    Future<AnalyticsDevice> Function()? device,
    AutofillCollector? collect,
    MethodChannel? android,
  }) => Analytics(
    env: env ?? _Release(),
    preference: store ?? preference,
    device:
        device ??
        () async => AnalyticsDevice.android(
          manufacturer: 'Samsung',
          model: 'SM-A546B',
          release: '17',
          shortestSide: 390,
        ),
    autofillCollector: collect,
    androidChannel: android,
    isTestLab: lab,
    clientFactory: () => MockClient((request) async {
      hits.add(request);
      return http.Response('', 204);
    }),
  );

  setUp(() {
    hits.clear();
    preference = _Preference();
  });
  tearDown(() => Env.value = null);

  test('web vault contains no tracking tags', () {
    final html = File('web/index.html').readAsStringSync();
    expect(
      html,
      isNot(matches(RegExp('gtag|googletagmanager|matomo|google-analytics'))),
    );
  });

  test(
    'unsupported, development, Test Lab and uncertain builds stay silent',
    () async {
      for (final analytics in [
        create(env: FDroid()),
        create(env: WebProduction()),
        create(env: Development()),
        create(env: _Release(EnvType.development)),
        create(lab: () async => true),
        create(lab: () async => throw StateError('unavailable')),
      ]) {
        await analytics.start(AppData());
        await analytics.setEnabled(true);
        expect(preference.writes, isEmpty);
        analytics.events.trackSave();
        analytics.trackError(ErrorSource.app);
        expect(analytics.enabled.value, isNull);
      }
      await pumpEventQueue();
      expect(hits, isEmpty);
    },
  );

  test('only bounded fields from approved events reach Matomo', () async {
    const private = 'private@example.invalid/vault.kdbx?secret=1234';
    final a = create();
    final ready = a.start(AppData((b) => b..lastBuildId = 2371));
    a.trackTiming('startup', 321);
    await ready;
    a.trackScreen('/main?$private');
    a.events.trackEvent(private, {'label': private});
    a.events.trackPreferences(setting: private, to: private);
    a.events.trackAttachmentAdd(AttachmentAddType.success, private, 87654);
    a.events.trackEvent('tryUnlock', {'action': private});
    a.events.trackOnboardingNew(label: private, action: private);
    a.trackError(ErrorSource.flutter);
    a.events.trackQuickUnlock(QuickUnlockResult.canceled);
    a.events.trackTryUnlock(action: TryUnlockResult.invalidFileStructure);
    a.events.trackSaveConflict(success: false);
    a.trackTiming('saveFile', 1689);
    a.events.trackAutofillMirror(success: false);
    a.events.trackAutofillFilter(matched: true);
    a.events.trackAutofillSelect();
    a.events
      ..trackAutofillSave(success: true)
      ..trackAutofillSave(success: false);
    await pumpEventQueue();
    expect(hits.map((hit) => hit.bodyFields['e_a']), [
      'launch',
      'startup',
      'onboardingNew',
      'errorFlutter',
      'quickUnlock',
      'unlock',
      'saveConflict',
      'saveFile',
      'mirror',
      'match',
      'selected',
      'save',
      'save',
    ]);
    expect(hits.map((hit) => hit.bodyFields['e_n']), [
      'upgrade',
      '250ms-1s',
      null,
      null,
      'canceled',
      'invalidFileStructure',
      'failed',
      '1-3s',
      'failure',
      'found',
      null,
      'saved',
      'failed',
    ]);
    for (final hit in hits) {
      expect(hit.url.toString(), 'https://stats.invalid/matomo.php');
      expect(hit.method, 'POST');
      expect(hit.followRedirects, isFalse);
      final fields = hit.bodyFields;
      expect(fields['dimension2'], '2385');
      expect(fields['dimension3'], '1.9.14');
      expect(fields['dimension9'], '17');
      expect(fields['dimension10'], 'samsung');
      expect(fields['dimension11'], 'Galaxy A54');
      expect(fields['dimension12'], 'phone');
      expect(fields.toString(), isNot(contains('SM-A546B')));
      expect(fields['_id'], matches(RegExp(r'^[a-f0-9]{16}$')));
      expect(
        fields.keys,
        everyElement(
          isIn([
            'rec',
            'apiv',
            'idsite',
            'url',
            'send_image',
            '_id',
            'e_c',
            'e_a',
            'e_n',
            for (var i = 1; i <= 6; i++) ...['dimension$i'],
            if (Platform.isLinux) ...['dimension7', 'dimension8'],
            for (var i = 9; i <= 12; i++) ...['dimension$i'],
          ]),
        ),
      );
      expect(fields.toString(), isNot(contains('private')));
    }
  });

  test(
    'setup requests are distinct from observed AutoFill state changes',
    () async {
      final analytics = create();
      await analytics.start(AppData());
      analytics.trackAutofillState(null);
      analytics.trackAutofillState(false);
      analytics.events.trackAutofillBanner(BannerAction.saved);
      analytics.trackAutofillState(false);
      analytics.trackAutofillState(true);
      analytics.trackAutofillState(true);
      await pumpEventQueue();
      expect(hits.skip(1).map((hit) => hit.bodyFields['e_n']), [
        'disabled',
        'requested',
        'enabled',
      ]);
    },
  );

  test('first screen and first vault survive startup, once per flow', () async {
    final analytics = create();
    final ready = analytics.start(AppData());
    analytics.trackScreen('/onboarding');
    analytics.trackScreen('/private?name=private');
    analytics.events.trackOnboardingNew(label: 'private');
    analytics.trackSetting(UsageSetting.chromePaired, true);
    await ready;
    analytics.trackSetting(UsageSetting.chromePaired, true);
    analytics.events.trackCreateFile();
    analytics.events.trackOpenFile();
    await pumpEventQueue();
    expect(hits.map((hit) => hit.bodyFields['e_a']), [
      'launch',
      'welcome',
      '/onboarding',
      'onboardingNew',
      'chromePaired',
      'createFile',
      'firstVault',
      'openFile',
    ]);
    expect(hits[1].bodyFields['e_n'], 'new');
    expect(hits[6].bodyFields['e_n'], 'created');
    expect(hits.map((r) => r.body).join(), isNot(contains('private')));
  });

  test('a picker never consumes or enters the onboarding funnel', () async {
    final analytics = create();
    await analytics.start(
      AppData((b) => b..onboardingStep = 'words'),
      fromAutoFill: true,
    );
    analytics.trackScreen('/onboarding');
    analytics.events.trackOpenFile();
    await pumpEventQueue();
    expect(hits.where((r) => r.bodyFields['e_c'] == 'onboarding'), isEmpty);
  });

  test('disabled startup cannot replay earlier steps after opt-in', () async {
    preference.enabled = false;
    final analytics = create();
    final ready = analytics.start(AppData());
    analytics.trackScreen('/onboarding');
    analytics.trackSetting(UsageSetting.provider, true);
    analytics.trackStorage(StorageOperation.choose, StorageBackend.url);
    analytics.trackIntegration(
      IntegrationAction.chromeFill,
      IntegrationResult.submitted,
      chromeVersion: '0.8.1',
    );
    await ready;
    await analytics.setEnabled(true);
    analytics.events.trackOpenFile();
    await pumpEventQueue();
    expect(hits.single.bodyFields['e_a'], 'openFile');
    expect(hits.single.bodyFields, isNot(contains('dimension13')));
  });

  test('the extension version belongs only to its Chrome action', () async {
    final analytics = create();
    final ready = analytics.start(AppData());
    analytics.trackIntegration(
      IntegrationAction.chromeFill,
      IntegrationResult.submitted,
      chromeVersion: '0.8.1',
    );
    await ready;
    analytics.trackSetting(UsageSetting.chromePaired, true);
    for (final action in [
      IntegrationAction.chromeCode,
      IntegrationAction.chromeSave,
      IntegrationAction.chromePasskeyCreate,
      IntegrationAction.chromePasskeySign,
      IntegrationAction.passwordFill,
    ]) {
      analytics.trackIntegration(
        action,
        IntegrationResult.failed,
        chromeVersion: '1.2.34',
      );
    }
    for (final version in [null, 'private', '0.8.1\n', '123456.1.1']) {
      analytics.trackIntegration(
        IntegrationAction.chromeFill,
        IntegrationResult.cancelled,
        chromeVersion: version,
      );
    }
    await pumpEventQueue();
    expect(
      hits.map((hit) => (hit.bodyFields['e_a'], hit.bodyFields['dimension13'])),
      [
        ('launch', null),
        ('chromeFill', '0.8.1'),
        ('chromePaired', null),
        ('chromeCode', '1.2.34'),
        ('chromeSave', '1.2.34'),
        ('chromePasskeyCreate', '1.2.34'),
        ('chromePasskeySign', '1.2.34'),
        ('passwordFill', null),
        ...List.filled(4, ('chromeFill', 'unknown')),
      ],
    );
    expect(hits.map((hit) => hit.body).join(), isNot(contains('private')));
  });

  test(
    'storage reports only the integration and successful first open',
    () async {
      final analytics = create();
      await analytics.start(AppData());
      analytics.trackScreen('/onboarding');
      analytics.events.trackOnboardingExisting();
      analytics.trackScreen('/openVault');
      analytics.trackStorage(
        StorageOperation.choose,
        StorageBackend.cloud('private'),
      );
      analytics.trackStorage(
        StorageOperation.open,
        StorageBackend.of(
          FileSourceUrl(
            Uri.parse('https://private.example/secret'),
            uuid: 'private',
          ),
        ),
      );
      analytics.events.trackOpenFile();
      analytics.trackStorage(
        StorageOperation.saveAs,
        StorageBackend.of(
          FileSourceLocal(
            FileSourceLocal.localFile('private.kdbx'),
            uuid: 'private',
          ),
        ),
      );
      await pumpEventQueue();
      expect(hits.map((r) => r.body).join(), isNot(contains('private')));
      final fields = hits.map((r) => r.bodyFields);
      expect(
        fields.singleWhere((f) => f['e_a'] == 'firstVault')['e_n'],
        'opened',
      );
      expect(fields.where((f) => f['e_c'] == 'storage').map((f) => f['e_n']), [
        'other',
        'url',
        'localOrPicker',
      ]);
      expect(
        [
          'GoogleDriveProvider',
          'OneDriveProvider',
          'DropboxProvider',
          'WebDavProvider',
          'AuthPassCloudProvider',
        ].map(StorageBackend.cloud),
        [
          StorageBackend.googleDrive,
          StorageBackend.oneDrive,
          StorageBackend.dropbox,
          StorageBackend.webDav,
          StorageBackend.authPassCloud,
        ],
      );
    },
  );

  test(
    'Apple counters and browser requests use bounded event values',
    () async {
      final analytics = create(
        collect: (_) async => {
          'passkeySign.submitted': 3,
          'passkeyCreate.cancelled': 1,
          'passwordFill.submitted': 5,
          'codeFill.submitted': 4,
          'chromeFill.submitted': 3,
          'passkeyCreate.private': 2,
          'passkeySign.failed': 256,
        },
      );
      await analytics.start(AppData());
      analytics.trackIntegration(
        IntegrationAction.chromeCode,
        IntegrationResult.submitted,
      );
      await pumpEventQueue();
      expect(
        hits.skip(1).map((hit) {
          final f = hit.bodyFields;
          return (f['e_a'], f['e_n'], f['e_v']);
        }),
        unorderedEquals([
          ('passkeySign', 'submitted', '3'),
          ('passkeyCreate', 'cancelled', '1'),
          ('passwordFill', 'submitted', '5'),
          ('codeFill', 'submitted', '4'),
          ('chromeCode', 'submitted', '1'),
        ]),
      );
    },
  );

  test('what AuthPass Cloud has is a fixed name', () async {
    final analytics = create();
    await analytics.start(AppData());
    CloudVaultsFound.values.forEach(analytics.trackCloudVaults);
    await pumpEventQueue();
    expect(
      hits
          .map((hit) => hit.bodyFields)
          .where((fields) => fields['e_c'] == 'cloud')
          .map((fields) => '${fields['e_a']} ${fields['e_n']}'),
      ['vaults none', 'vaults one', 'vaults several', 'vaults failed'],
    );
  });

  test('steps of the first vault are fixed names', () async {
    final analytics = create();
    await analytics.start(AppData((b) => b..onboardingStep = 'typeWords'));
    analytics.trackOnboarding(OnboardingStep.words, OnboardingOutcome.seen);
    analytics.trackOnboarding(
      OnboardingStep.typeWords,
      OnboardingOutcome.doneWithHelp,
    );
    await pumpEventQueue();
    expect(
      hits
          .skip(1)
          .map((hit) => hit.bodyFields)
          .map((fields) => (fields['e_c'], fields['e_a'], fields['e_n'])),
      [
        ('onboarding', 'stopped', 'typeWords'),
        ('onboarding', 'words', 'seen'),
        ('onboarding', 'typeWords', 'doneWithHelp'),
      ],
    );

    hits.clear();
    final unknown = create();
    await unknown.start(AppData((b) => b..onboardingStep = 'private'));
    await pumpEventQueue();
    expect(hits.map((hit) => hit.bodyFields['e_a']), ['launch']);
  });

  test('what is done after a while has fixed names, too', () async {
    final analytics = create();
    await analytics.start(AppData());
    analytics.trackOnboardingCheck(OnboardingCheck.after7days, [
      OnboardingStep.firstLogin,
      OnboardingStep.secondPlace,
    ]);
    await pumpEventQueue();
    expect(
      hits.skip(1).map((hit) => (hit.bodyFields['e_a'], hit.bodyFields['e_n'])),
      [
        ('after7days', 'opened'),
        ('after7days', 'firstLogin'),
        ('after7days', 'secondPlace'),
      ],
    );
  });

  test('no step is sent after the opt-out', () async {
    preference.enabled = false;
    final analytics = create();
    await analytics.start(AppData((b) => b..onboardingStep = 'words'));
    analytics.trackOnboarding(OnboardingStep.words, OnboardingOutcome.done);
    analytics.trackOnboardingCheck(OnboardingCheck.after28days, [
      OnboardingStep.firstLogin,
    ]);
    await pumpEventQueue();
    expect(hits, isEmpty);
  });

  test('unrecognized build, installer and branch names are discarded', () {
    final dimensions = releaseDimensions(
      info,
      distribution: 'msix',
      track: 'stable',
    );
    expect(dimensions['dimension4'], 'msix');
    expect(dimensions['dimension5'], 'stable');
    expect(
      releaseDimensions(
        info,
        installer: 'com.sec.android.app.samsungapps',
      )['dimension4'],
      'samsungapps',
    );
    for (final entry in {
      'com.apple.testflight': 'ios-sandbox',
      'com.apple': 'ios',
      'snap': 'snap',
      'flatpak': 'flatpak',
    }.entries) {
      expect(
        releaseDimensions(info, installer: entry.key)['dimension4'],
        entry.value,
      );
    }
    final unknown = releaseDimensions(
      info.rebuild((b) => b..version = 'private'),
      distribution: 'private',
      installer: 'private',
      track: 'private',
    );
    expect(unknown.values, isNot(contains('private')));
  });

  test('device dimensions keep only recognized, coarse values', () {
    final phone = AnalyticsDevice.apple(
      version: '18.7.12',
      modelName: 'iPhone XR',
      mac: false,
    );
    expect(phone.dimensions.values, ['18.7', 'apple', 'iPhone XR', 'phone']);
    expect(
      AnalyticsDevice.apple(
        version: '27.0',
        modelName: 'iPad Air 11-inch',
        mac: false,
      ).type,
      'tablet',
    );
    expect(
      AnalyticsDevice.apple(
        version: '27.0',
        modelName: 'MacBook Pro (private)',
        mac: true,
      ).family,
      'MacBook Pro',
    );
    final tablet = AnalyticsDevice.android(
      manufacturer: 'private',
      release: '17-private',
      model: 'private',
      shortestSide: 650,
    );
    expect(tablet.dimensions.values, ['unknown', 'other', 'other', 'tablet']);
    expect(
      AnalyticsDevice.android(
        manufacturer: 'google',
        release: '16',
        model: 'Pixel 9 private',
        shortestSide: null,
      ).dimensions.values,
      ['16', 'google', 'other', 'unknown'],
    );
    expect(
      AnalyticsDevice.apple(
        version: 'private',
        modelName: 'iPhone 16 private',
        mac: false,
      ).dimensions.values,
      ['unknown', 'apple', 'iPhone', 'phone'],
    );
  });

  test(
    'concurrent engines share an ID across launches until opt-out',
    () async {
      final directory = await Directory.systemTemp.createTemp('visitor-');
      addTearDown(() => directory.delete(recursive: true));
      final marker = File('${directory.path}/analytics-disabled');
      AnalyticsPreference store() => AnalyticsPreference(marker: marker);
      final ids = await Future.wait(
        List.generate(8, (_) => store().visitorId(create: true)),
      );
      final id = ids.toSet().single;
      expect(id, matches(RegExp(r'^[0-9a-f]{16}$')));
      final sent = Completer<void>();
      final picker = Analytics(
        env: _Release(),
        preference: store(),
        device: () async => AnalyticsDevice.apple(
          version: '18.7',
          modelName: 'iPhone XR',
          mac: false,
        ),
        clientFactory: () => MockClient((request) async {
          hits.add(request);
          sent.complete();
          return http.Response('', 204);
        }),
      );
      await picker.start(AppData((b) => b..lastBuildId = 2371));
      await sent.future;
      expect(hits.single.bodyFields['_id'], id);
      await store().save(false);
      expect(await store().visitorId(create: true), isNull);
      expect(
        File('${directory.path}/analytics/current/id').existsSync(),
        isFalse,
      );
      await store().save(true);
      final next = await store().visitorId(create: true);
      expect(next, isNotNull);
      expect(next, isNot(id));
      final stopped = Completer<void>();
      picker.enabled.addListener(() => stopped.complete());
      picker.events.trackSave();
      await stopped.future;
      expect(hits, hasLength(1));
    },
  );

  test('disabled startup finishes an interrupted visitor deletion', () async {
    final directory = await Directory.systemTemp.createTemp('visitor-');
    addTearDown(() => directory.delete(recursive: true));
    final marker = File('${directory.path}/analytics-disabled');
    final store = AnalyticsPreference(marker: marker);
    expect(await store.visitorId(create: true), isNotNull);
    await marker.create();
    await create(store: AnalyticsPreference(marker: marker)).start(AppData());
    expect(
      File('${directory.path}/analytics/current/id').existsSync(),
      isFalse,
    );
    expect(marker.existsSync(), isTrue);
    expect(hits, isEmpty);
  });

  test('a corrupt ID stays local and explicit re-enable replaces it', () async {
    final directory = await Directory.systemTemp.createTemp('visitor-');
    addTearDown(() => directory.delete(recursive: true));
    final store = AnalyticsPreference(
      marker: File('${directory.path}/analytics-disabled'),
    );
    final file = File('${directory.path}/analytics/current/id');
    await file.create(recursive: true);
    await file.writeAsBytes([0xff, 0x00]);
    final app = create(store: store);
    await app.start(AppData());
    expect(app.enabled.value, isFalse);
    expect(hits, isEmpty);
    await app.setEnabled(true);
    expect(await store.visitorId(), matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(app.enabled.value, isTrue);
  });

  test('an existing opt-out skips device collection and ID creation', () async {
    final directory = await Directory.systemTemp.createTemp('visitor-');
    addTearDown(() => directory.delete(recursive: true));
    final marker = await File('${directory.path}/analytics-disabled').create();
    var reads = 0;
    final app = create(
      store: AnalyticsPreference(marker: marker),
      device: () async {
        reads++;
        throw StateError('unexpected access');
      },
    );
    await app.start(AppData());
    expect(app.enabled.value, isFalse);
    expect(reads, 0);
    expect(directory.listSync(), hasLength(1));
    expect(hits, isEmpty);
  });

  test('a stale profile write cannot undo another engine’s opt-out', () async {
    final directory = await Directory(
      '.dart_tool',
    ).createTemp('analytics-test-');
    addTearDown(() => directory.delete(recursive: true));
    final marker = File('${directory.path}/analytics-disabled');
    final settings = File('${directory.path}/AppData.json');
    AnalyticsPreference store() => AnalyticsPreference(marker: marker);
    final first = store();
    final second = store();
    expect(await first.isEnabled(), isTrue);
    expect(await second.isEnabled(), isTrue);
    final stale = jsonEncode(
      AppData((b) => b..theme = AppDataTheme.dark).toJson(),
    );
    await Future.wait<void>([
      first.save(false),
      settings.writeAsString(stale),
    ]);
    await settings.writeAsString(stale);
    final restarted = create(store: store());
    await restarted.start(
      serializers.deserializeWith(
        AppData.serializer,
        jsonDecode(await settings.readAsString()) as Map<String, dynamic>,
      )!,
    );
    expect(restarted.enabled.value, isFalse);
    expect(hits, isEmpty);
    expect(await second.isEnabled(), isFalse);
    expect(await store().isEnabled(), isFalse);
    await second.save(true);
    expect(await first.isEnabled(), isTrue);
  });

  test('only known AutoFill outcomes with bounded counts are sent', () async {
    const private = 'private@example.invalid/vault.kdbx';
    final a = create(
      collect: (enabled) async => {
        private: 1,
        'submitted': 8,
        'failed': 256,
        'cancelled': private,
        'noMatch': 0,
        'unavailable': -1,
      },
    );
    await a.start(AppData());
    await pumpEventQueue();
    final outcomes = hits
        .map((hit) => hit.bodyFields)
        .where((fields) => fields['e_c'] == 'autofill');
    expect(outcomes.map((f) => (f['e_a'], f['e_n'], f['e_v'])), [
      ('handoff', 'submitted', '8'),
    ]);
    for (final hit in hits) {
      expect(hit.bodyFields.toString(), isNot(contains(private)));
    }
  });

  test(
    'Android reports only drained counts and clears them on opt-out',
    () async {
      const channel = MethodChannel('app.authpass/misc');
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'collectAutofillOutcomes' && calls.length == 3) {
          return {'failed': 1};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final a = create(android: channel);
      await a.start(AppData());
      a.trackAutofillOutcome(AutofillOutcome.failed);
      await pumpEventQueue();
      expect(hits.single.bodyFields['e_a'], 'launch');
      await a.collectAutofillOutcomes();
      await pumpEventQueue();
      await a.setEnabled(false);
      a.trackAutofillOutcome(AutofillOutcome.submitted);
      await pumpEventQueue();
      expect(calls.map((call) => call.method), [
        'collectAutofillOutcomes',
        'recordAutofillOutcome',
        'collectAutofillOutcomes',
        'collectAutofillOutcomes',
        'collectAutofillOutcomes',
      ]);
      expect(calls[1].arguments, {'build': 2385, 'outcome': 'failed'});
      expect(calls.last.arguments, {'build': 2385, 'enabled': false});
      expect(hits, hasLength(2));
      expect(hits.last.bodyFields, containsPair('e_a', 'handoff'));
      expect(hits.last.bodyFields, containsPair('e_n', 'failed'));
      expect(hits.last.bodyFields, containsPair('e_v', '1'));
    },
  );

  test(
    'a stale picker cannot resume counting after another engine opts out',
    () async {
      const channel = MethodChannel('app.authpass/misc');
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      var active = false;
      final records = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'collectAutofillOutcomes') {
          active = (call.arguments as Map<Object?, Object?>)['enabled'] == true;
        } else {
          records.add(call.arguments);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final app = create(android: channel);
      final picker = create(android: channel);
      await app.start(AppData());
      await picker.start(AppData());
      await pumpEventQueue();
      expect(active, isTrue);
      // Resume once during the preference write and once after it.
      final gate = preference.gate = Completer<void>();
      final saved = app.setEnabled(false);
      await picker.collectAutofillOutcomes();
      gate.complete();
      await saved;
      expect(active, isFalse);
      await picker.collectAutofillOutcomes();
      picker.trackAutofillOutcome(AutofillOutcome.cancelled);
      await pumpEventQueue();
      expect(active, isFalse);
      expect(records, isEmpty);
      expect(picker.enabled.value, isFalse);
    },
  );

  for (final resumeWhileOff in [false, true]) {
    test(
      'a stale picker leaves new counters alone (resumed while off: $resumeWhileOff)',
      () async {
        const channel = MethodChannel('app.authpass/misc');
        final messenger = TestWidgetsFlutterBinding.ensureInitialized()
            .defaultBinaryMessenger;
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final app = create(android: channel);
        final picker = create(android: channel);
        await app.start(AppData());
        await picker.start(AppData());
        await pumpEventQueue();
        await app.setEnabled(false);
        if (resumeWhileOff) {
          await picker.collectAutofillOutcomes();
          await pumpEventQueue();
        }
        await app.setEnabled(true);
        await pumpEventQueue();
        expect(calls.last.arguments, {'build': 2385, 'enabled': true});
        calls.clear();
        hits.clear();
        picker.events.trackSave();
        await pumpEventQueue();
        await picker.collectAutofillOutcomes();
        picker.trackAutofillOutcome(AutofillOutcome.submitted);
        await pumpEventQueue();
        expect(picker.enabled.value, isFalse);
        expect(hits, isEmpty);
        expect(calls, isEmpty);
      },
    );
  }

  test('a stale picker checks opt-out even without a resume', () async {
    const channel = MethodChannel('app.authpass/misc');
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final picker = create(android: channel);
    await picker.start(AppData());
    await pumpEventQueue();
    await preference.save(false);
    picker.trackAutofillOutcome(AutofillOutcome.cancelled);
    await pumpEventQueue();
    expect(calls, isNot(contains('recordAutofillOutcome')));
    expect(picker.enabled.value, isFalse);
  });

  test('an old preference read cannot rearm counters after opt-out', () async {
    final calls = <bool>[];
    final a = create(
      collect: (enabled) async {
        calls.add(enabled);
        return {};
      },
    );
    await a.start(AppData());
    await pumpEventQueue();
    final gate = preference.readGate = Completer<bool>();
    final resume = a.collectAutofillOutcomes();
    await a.setEnabled(false);
    gate.complete(true);
    await resume;
    expect(calls, [true, false]);
  });

  test('an unreadable opt-out marker disables local counters', () async {
    final calls = <bool>[];
    final a = create(
      collect: (enabled) async {
        calls.add(enabled);
        return {};
      },
    );
    await a.start(AppData());
    await pumpEventQueue();
    final gate = preference.readGate = Completer<bool>();
    final resume = a.collectAutofillOutcomes();
    gate.completeError(const FileSystemException('unreadable'));
    await resume;
    // The disabled collector rechecks the shared visitor before clearing.
    await pumpEventQueue();
    expect(calls, [true, false]);
    expect(a.enabled.value, isFalse);
    expect(hits.single.bodyFields['e_a'], 'launch');
  });

  test('opt-out clears counters and drops an in-flight iOS batch', () async {
    final pending = Completer<Map<String, Object?>>();
    final calls = <bool>[];
    final a = create(
      collect: (enabled) async {
        calls.add(enabled);
        if (calls.length == 1) {
          return pending.future;
        }
        return enabled ? {} : {'submitted': 3};
      },
    );
    await a.start(AppData());
    await pumpEventQueue();
    await a.setEnabled(false);
    a.trackAutofillOutcome(AutofillOutcome.submitted);
    await a.setEnabled(true);
    pending.complete({'submitted': 4});
    await pumpEventQueue();
    expect(calls, [true, false, false, true]);
    expect(hits.single.bodyFields['e_a'], 'launch');
  });

  test('disabled startup and resume never enable provider counters', () async {
    preference.enabled = false;
    final calls = <bool>[];
    final a = create(
      collect: (enabled) async {
        calls.add(enabled);
        throw StateError('unavailable');
      },
    );
    await a.collectAutofillOutcomes();
    await a.start(AppData());
    await a.collectAutofillOutcomes();
    await pumpEventQueue();
    expect(calls, [false, false]);
    expect(hits, isEmpty);
  });

  test('another engine can stop a running sender', () async {
    final a = create();
    await a.start(AppData());
    await pumpEventQueue();
    await preference.save(false);
    a.events.trackSave();
    await pumpEventQueue();
    expect(hits, hasLength(1));
    expect(a.enabled.value, isFalse);
  });

  test(
    'opt-out drops pending events and resets the session',
    () async {
      final a = create();
      await a.start(AppData());
      await pumpEventQueue();
      final id = hits.single.bodyFields['_id'];
      expect(hits.single.bodyFields['e_n'], 'firstRun');
      final gate = preference.gate = Completer<void>();
      final saved = a.setEnabled(false);
      a.events.trackSave();
      a.trackError(ErrorSource.dart);
      gate.complete();
      await saved;
      final b = create();
      await b.start(AppData());
      expect(b.enabled.value, isFalse);
      b.events.trackOpenFile();
      await b.setEnabled(true);
      b.events.trackCreateFile();
      await pumpEventQueue();
      expect(hits, hasLength(2));
      expect(hits.last.bodyFields['e_a'], 'createFile');
      expect(hits.last.bodyFields['_id'], isNot(id));
    },
  );

  testWidgets('usage switch defaults on and fails closed on a write failure', (
    tester,
  ) async {
    final a = create();
    await a.start(AppData());
    preference.failNext = true;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: UsageStatisticsTile(analytics: a)),
      ),
    );
    final tile = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.textContaining('Could not save'), findsOneWidget);
    await tester.tap(find.byIcon(AppIcons.save));
    await tester.pumpAndSettle();
    expect(preference.writes, [false, false]);
    expect(find.textContaining('Could not save'), findsNothing);

    preference.failNext = true;
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(a.enabled.value, isFalse);
    expect(await preference.isEnabled(), isFalse);
    expect(find.textContaining('Could not save'), findsOneWidget);
    await tester.tap(find.byIcon(AppIcons.save));
    await tester.pumpAndSettle();
    expect(preference.writes, [false, false, true, true]);
    expect(a.enabled.value, isTrue);
    expect(find.textContaining('Could not save'), findsNothing);
  });
}
