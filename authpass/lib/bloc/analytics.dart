import 'dart:async';
import 'dart:io'
    show Directory, File, FileSystemException, PathNotFoundException;
import 'dart:math' show Random;

import 'package:analytics_event/analytics_event.dart';
import 'package:authpass/autofill/android_autofill.dart';
import 'package:authpass/autofill/autofill_identities.dart';
import 'package:authpass/bloc/analytics_device.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/linux_system.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

part 'analytics.g.dart';

/// The build variant describes an artifact. One artifact can ship via several
/// stores. Never infer a download source from a filename or installer URL.
@NonNls
Map<String, String> releaseDimensions(
  AppInfo info, {
  String distribution = const String.fromEnvironment('AUTHPASS_DISTRIBUTION'),
  String track = const String.fromEnvironment('AUTHPASS_RELEASE_TRACK'),
  String? installer,
}) {
  const variants = {
    'playstore',
    'playstoredev',
    'sideload',
    'amazon',
    'samsungapps',
    'huawei',
    'ios',
    'macos',
    'linux',
    'windows',
    'windowsportable',
    'msix',
  };
  final channel = switch (installer) {
    'com.apple.testflight' => 'ios-sandbox',
    'com.apple' => 'ios',
    'com.android.vending' when distribution != 'playstoredev' => 'playstore',
    'snap' => 'snap',
    'flatpak' => 'flatpak',
    'com.sec.android.app.samsungapps' => 'samsungapps',
    'com.huawei.appmarket' => 'huawei',
    'com.amazon.venezia' => 'amazon',
    _ => variants.contains(distribution) ? distribution : 'unknown',
  };
  final architecture = RegExp(
    r'_(arm64|arm|x64|ia32|riscv64)"?$',
  ).firstMatch(AuthPassPlatform.version)?.group(1);
  return {
    'dimension1': AuthPassPlatform.operatingSystem,
    'dimension2': info.buildNumber.toString(),
    'dimension3': RegExp(r'^\d+\.\d+\.\d+$').hasMatch(info.version)
        ? info.version
        : 'unknown',
    'dimension4': channel,
    'dimension5': const {'stable', 'beta', 'development'}.contains(track)
        ? track
        : 'unknown',
    'dimension6': architecture ?? 'unknown',
  };
}

/// Which Linux systems are used, to know what to test. Only names from a fixed
/// list are reported.
@NonNls
Map<String, String> linuxDimensions({
  required String? osRelease,
  required String? currentDesktop,
}) => {
  'dimension7': linuxDistribution(osRelease),
  'dimension8': linuxDesktop(currentDesktop),
};

/// Other Flutter engines and desktop processes can write stale AppData
/// snapshots. Only an explicit preference change may clear this marker.
class AnalyticsPreference {
  AnalyticsPreference({File? marker}) : _override = marker;

  final File? _override;
  late final Future<File> _marker = _resolve();
  late final Future<Directory> _folder = _visitorFolder();

  @NonNls
  Future<Directory> _visitorFolder() async {
    final parent = (await _marker).parent.path;
    if (_override == null &&
        (AuthPassPlatform.isIOS || AuthPassPlatform.isMacOS)) {
      // The app sets the backup exclusion before we write anything.
      final path = await AutofillIdentities().analyticsDirectory(parent);
      if (path == null) {
        throw const FileSystemException();
      }
      return Directory(path);
    }
    return Directory(p.join(parent, 'analytics'));
  }

  @NonNls
  Future<File> _resolve() async =>
      _override ??
      (await PathUtils().getAppDataDirectory()).childFile('analytics-disabled');

  Future<bool> isEnabled() async {
    final marker = await _marker;
    try {
      // A metadata lookup distinguishes a missing file from an I/O failure.
      await marker.length();
      return false;
    } on PathNotFoundException {
      return true;
    }
  }

  // Publish a complete, nonempty directory. A concurrent engine cannot
  // replace it by renaming its own directory over it, even in one process.
  @NonNls
  Future<String?> visitorId({bool create = false}) async {
    if (!await isEnabled()) {
      if (create) {
        // Finish an opt-out interrupted after the marker was written.
        try {
          await _forgetVisitor(onlyIfDisabled: true);
        } on FileSystemException {
          // Stay disabled and retry at the next startup.
        }
      }
      return null;
    }
    final folder = await _folder;
    final current = Directory(p.join(folder.path, 'current'));
    final file = File(p.join(current.path, 'id'));
    String id;
    try {
      id = String.fromCharCodes(await file.readAsBytes());
    } on PathNotFoundException {
      if (!create) {
        return null;
      }
      await folder.create(recursive: true);
      final pending = await folder.createTemp();
      try {
        final random = Random.secure();
        final value = List.generate(
          8,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        await File(p.join(pending.path, 'id')).writeAsString(value);
        try {
          await pending.rename(current.path);
        } on FileSystemException {
          // Another engine may have published first. Read its ID below.
        }
      } finally {
        if (pending.existsSync()) {
          await pending.delete(recursive: true);
        }
      }
      id = String.fromCharCodes(await file.readAsBytes());
      if (!await isEnabled()) {
        await _forgetVisitor(onlyIfDisabled: true);
        return null;
      }
    }
    return RegExp(r'^[0-9a-f]{16}$').hasMatch(id) ? id : null;
  }

  @NonNls
  Future<void> _forgetVisitor({bool onlyIfDisabled = false}) async {
    final current = Directory(p.join((await _folder).path, 'current'));
    // Another engine might have re-enabled while the platform found the folder.
    if (onlyIfDisabled && await isEnabled()) {
      return;
    }
    try {
      await File(p.join(current.path, 'id')).delete();
      await current.delete();
    } on PathNotFoundException {
      // A profile may have opted out before its first report.
    }
  }

  Future<void> save(bool enabled) async {
    final marker = await _marker;
    if (!enabled) {
      await marker.create(recursive: true);
      await _forgetVisitor(onlyIfDisabled: true);
      return;
    }
    if (await visitorId() != null) {
      return;
    }
    // Discard a malformed ID or finish an interrupted opt-out first.
    await _forgetVisitor();
    try {
      await marker.delete();
    } on PathNotFoundException {
      // Another instance has already enabled reporting.
    }
  }
}

typedef AutofillCollector =
    Future<Map<String, Object?>?> Function(bool enabled);

class Analytics {
  Analytics({
    required this.env,
    http.Client Function()? clientFactory,
    Future<bool> Function()? isTestLab,
    AnalyticsPreference? preference,
    Future<AnalyticsDevice> Function()? device,
    AutofillCollector? autofillCollector,
    MethodChannel? androidChannel,
  }) : _preference = preference ?? AnalyticsPreference(),
       _device = device ?? AnalyticsDevice.current,
       _android = androidChannel ?? (AuthPassPlatform.isAndroid ? _misc : null),
       _collect =
           autofillCollector ??
           (androidChannel == null &&
                   (AuthPassPlatform.isIOS || AuthPassPlatform.isMacOS)
               ? AutofillIdentities().collectOutcomes
               : null),
       _clientFactory = clientFactory ?? http.Client.new,
       _isTestLab = isTestLab ?? _checkTestLab {
    // Registration disables analytics_event's unbounded pre-registration queue
    // even on builds which can never send events.
    events.registerTracker(_onEvent);
  }

  final Env env;
  final AnalyticsPreference _preference;
  final Future<AnalyticsDevice> Function() _device;
  final AutofillCollector? _collect;
  final MethodChannel? _android;
  late final int _build;
  final AnalyticsEvents events = _$AnalyticsEvents();
  final http.Client Function() _clientFactory;
  final Future<bool> Function() _isTestLab;
  final enabled = ValueNotifier<bool?>(null);
  http.Client? _client;
  Map<String, String> _base = {};
  late Uri _endpoint;
  int? _startupMs;
  bool _starting = false;
  final _settings = <UsageSetting, bool>{};
  // Only a launcher with no vault history can enter the first-vault funnel.
  String? _welcome;
  bool _onboarding = false;
  // Only reviewed labels, while the initial preference check is in flight.
  final _startupEvents = <(String, String, String?, int?, String?)>[];

  @NonNls
  static Future<bool> _checkTestLab() async {
    if (!AuthPassPlatform.isAndroid) {
      return false;
    }
    return await _misc.invokeMethod<bool>('isFirebaseTestLab') ?? true;
  }

  @NonNls
  Future<void> start(AppData data, {bool fromAutoFill = false}) async {
    final config = env.secrets?.analyticsMatomo;
    if (AuthPassPlatform.isWeb || env.isDebug || config == null) {
      return;
    }
    try {
      _starting = true;
      if (!fromAutoFill && data.isFirstRun) {
        _welcome = data.lastBuildId == null ? 'new' : 'returning';
      }
      _endpoint = Uri.parse(config.url);
      if (_endpoint.scheme != 'https' || await _isTestLab()) {
        return;
      }
      final info = await env.getAppInfo();
      _build = info.buildNumber;
      String? installer;
      if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
        installer = (await PackageInfo.fromPlatform()).installerStore;
        if (installer == 'com.apple.simulator') {
          return;
        }
      } else if (AuthPassPlatform.isLinux) {
        if (AuthPassPlatform.environment['SNAP_NAME'] == 'authpass') {
          installer = 'snap';
        } else if (AuthPassPlatform.environment['FLATPAK_ID'] ==
            'app.authpass.AuthPass') {
          installer = 'flatpak';
        }
      }
      _base = {
        'idsite': config.siteId,
        'rec': '1',
        'apiv': '1',
        'send_image': '0',
        'url': 'https://authpass.app/native/',
        ...releaseDimensions(info, installer: installer),
        if (AuthPassPlatform.isLinux) ...{
          ...linuxDimensions(
            osRelease: readOsRelease(osReleasePaths(installer)),
            currentDesktop: AuthPassPlatform.environment['XDG_CURRENT_DESKTOP'],
          ),
        },
      };
      await _enableIfAllowed();
      _starting = false;
      final previous = data.lastBuildId;
      _send(
        'app',
        'launch',
        previous == null
            ? 'firstRun'
            : previous < info.buildNumber
            ? 'upgrade'
            : previous > info.buildNumber
            ? 'downgrade'
            : 'returning',
      );
      final step = OnboardingStep.values.asNameMap()[data.onboardingStep];
      if (!fromAutoFill && step != null) {
        _send('onboarding', 'stopped', step.name);
      }
      for (final (category, action, outcome, count, version)
          in _startupEvents) {
        _send(category, action, outcome, count, version);
      }
    } catch (_) {
      // Analytics failures must never enter the application's error reporter.
      _client?.close();
      _client = null;
      enabled.value = null;
    } finally {
      _starting = false;
      _startupEvents.clear();
      if (_client == null) {
        _settings.clear();
        _welcome = null;
        _onboarding = false;
      }
      final elapsed = _startupMs;
      _startupMs = null;
      if (elapsed != null) {
        trackTiming('startup', elapsed);
      }
    }
  }

  Future<void> _enableIfAllowed() async {
    final id = await _preference.visitorId(create: true);
    if (id != null) {
      _base.addAll((await _device()).dimensions);
    }
    _setVisitor(id);
  }

  @NonNls
  void _setVisitor(String? visitor, {bool optingOut = false}) {
    _client?.close();
    _client = null;
    if (visitor != null) {
      _base['_id'] = visitor;
      _client = _clientFactory();
    } else {
      _settings.clear();
      _welcome = null;
      _onboarding = false;
      _base.remove('_id');
    }
    enabled.value = visitor != null;
    unawaited(collectAutofillOutcomes(optingOut: optingOut));
  }

  Future<void> setEnabled(bool value) async {
    if (enabled.value == null) {
      return;
    }
    _setVisitor(null, optingOut: !value);
    await _preference.save(value);
    if (value) {
      await _enableIfAllowed();
    } else if (_android != null && _client == null) {
      // A second engine may have resumed while the marker was being saved.
      await collectAutofillOutcomes();
    }
  }

  /// Send only the explicitly reviewed events below. The generated tracker
  /// accepts arbitrary parameters, including strings supplied by a vault.
  @NonNls
  void _onEvent(String action, Map<String, Object?> params) {
    switch (action) {
      case 'onboardingNew':
      case 'onboardingExisting':
        _send('onboarding', action);
      case 'openFile':
      case 'createFile':
      case 'save':
        _send('vault', action);
        if (action != 'save') {
          _welcome = null;
        }
        if (_onboarding && action != 'save') {
          _onboarding = false;
          _send(
            'onboarding',
            'firstVault',
            action == 'createFile' ? 'created' : 'opened',
          );
        }
      case 'saveConflict':
        _send('vault', action, params['success'] == true ? 'merged' : 'failed');
      case 'tryUnlock':
        for (final result in TryUnlockResult.values) {
          if (params['action'] == result.toString()) {
            _send('vault', 'unlock', result.name);
            return;
          }
        }
      case 'quickUnlock':
        for (final result in QuickUnlockResult.values) {
          if (params['result'] == result.toString()) {
            _send('vault', action, result.name);
            return;
          }
        }
      case 'autofillBanner':
        if (params['action'] == BannerAction.saved.toString()) {
          _send('autofill', 'setup', 'requested');
        } else if (params['action'] == BannerAction.dismissed.toString()) {
          _send('autofill', 'setup', 'dismissed');
        }
      case 'autofillMirror':
        _send(
          'autofill',
          'mirror',
          params['success'] == true ? 'success' : 'failure',
        );
      case 'autofillSave':
        _send(
          'autofill',
          'save',
          params['success'] == true ? 'saved' : 'failed',
        );
      case 'autofillFilter':
        _send(
          'autofill',
          'match',
          params['matched'] == true ? 'found' : 'none',
        );
      case 'autofillSelect':
        _send('autofill', 'selected');
    }
  }

  @NonNls
  static const _misc = MethodChannel('app.authpass/misc');

  void trackAutofillOutcome(AutofillOutcome outcome) {
    final client = _client;
    if (client != null && _android != null) {
      unawaited(_recordAndroidOutcome(client, outcome));
    }
  }

  // Check the shared opt-out before local collection as well as transmission.
  // A picker can outlive a preference change in the launcher engine.
  Future<bool> _canReport(http.Client client) async {
    // Another engine may have opted out and back in since the last event.
    final id = await _preference.visitorId().catchError((Object _) => null);
    final allowed = id != null && id == _base['_id']; // NON-NLS
    if (!identical(_client, client)) {
      return false;
    }
    if (!allowed) {
      _setVisitor(null);
    }
    return allowed;
  }

  @NonNls
  Future<void> _recordAndroidOutcome(
    http.Client client,
    AutofillOutcome outcome,
  ) async {
    try {
      if (!await _canReport(client)) {
        return;
      }
      await _android?.invokeMethod<void>('recordAutofillOutcome', {
        'build': _build,
        'outcome': outcome.name,
      });
    } catch (_) {
      // The private picker engine may already have shut down.
    }
  }

  /// Drain aggregate counters once on launch/resume. Disabling reporting
  /// removes the shared file, including any pending counts.
  @NonNls
  Future<void> collectAutofillOutcomes({bool optingOut = false}) async {
    final collect = _collect;
    final client = _client;
    final android = _android;
    if (enabled.value == null || (collect == null && android == null)) {
      return;
    }
    try {
      if (client != null && !await _canReport(client)) {
        return;
      }
      if (client == null && !optingOut) {
        // A disabled picker can outlive an off/on cycle in the launcher.
        // It must neither drain nor delete the new visitor's counters.
        final current = await _preference.visitorId().catchError(
          (Object _) => null,
        );
        if (current != null || _client != null) {
          return;
        }
      }
      final totals = collect != null
          ? await collect(client != null)
          : await android!.invokeMapMethod<String, Object?>(
              'collectAutofillOutcomes',
              {'build': _build, 'enabled': client != null},
            );
      if (client == null || !identical(client, _client)) {
        return;
      }
      final names = [
        for (final outcome in AutofillOutcome.values) ...[outcome.name],
        // iOS also reports a picker with no matching entries.
        if (collect != null) ...['noMatch'],
      ];
      for (final name in names) {
        final count = totals?[name];
        if (count is int && count > 0 && count <= 255) {
          _send('autofill', 'handoff', name, count);
        }
      }
      if (collect != null) {
        for (final action in const [
          IntegrationAction.passwordFill,
          IntegrationAction.codeFill,
          IntegrationAction.passkeySign,
          IntegrationAction.passkeyCreate,
        ]) {
          for (final result in IntegrationResult.values) {
            final count = totals?['${action.name}.${result.name}'];
            if (count is int && count > 0 && count <= 255) {
              _send('autofill', action.name, result.name, count);
            }
          }
        }
      }
    } catch (_) {
      // A missing channel or an unreadable cache must not affect the vault.
    }
  }

  /// State observed by the main app, independent of the setup prompt result.
  void trackAutofillState(bool? state) =>
      trackSetting(UsageSetting.provider, state);

  @NonNls
  void trackSetting(UsageSetting setting, bool? state) {
    if ((_client == null && !_starting) ||
        state == null ||
        _settings[setting] == state) {
      return;
    }
    _settings[setting] = state;
    _send('autofill', setting.name, state ? 'enabled' : 'disabled');
  }

  @NonNls
  void trackIntegration(
    IntegrationAction action,
    IntegrationResult result, {
    String? chromeVersion,
  }) {
    // Keep the extension version on this action only. An older store build
    // doesn't supply one, even if a previous request did.
    final version = switch (action) {
      IntegrationAction.chromeFill ||
      IntegrationAction.chromeCode ||
      IntegrationAction.chromeSave ||
      IntegrationAction.chromePasskeySign ||
      IntegrationAction.chromePasskeyCreate =>
        chromeVersion != null && _chromeVersion.hasMatch(chromeVersion)
            ? chromeVersion
            : 'unknown',
      _ => null,
    };
    _send('autofill', action.name, result.name, 1, version);
  }

  @NonNls
  static final _chromeVersion = RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$');

  @NonNls
  void trackStorage(StorageOperation operation, StorageBackend backend) =>
      _send('storage', operation.name, backend.name);

  /// Through `OnboardingProgress`, which counts only the first vault.
  @NonNls
  void trackOnboarding(OnboardingStep step, OnboardingOutcome outcome) =>
      _send('onboarding', step.name, outcome.name);

  /// Which steps were [done] by now. Also counts all who still use the vault,
  /// to compare with.
  @NonNls
  void trackOnboardingCheck(
    OnboardingCheck check,
    Iterable<OnboardingStep> done,
  ) {
    _send('onboarding', check.name, 'opened');
    for (final step in done) {
      _send('onboarding', check.name, step.name);
    }
  }

  /// What AuthPass Cloud has for somebody who wants to open a vault from there.
  @NonNls
  void trackCloudVaults(CloudVaultsFound found) =>
      _send('cloud', 'vaults', found.name);

  @NonNls
  void trackError(ErrorSource source) => _send('error', source.eventAction);

  @NonNls
  void trackScreen(String screenName) {
    if (screenName == '/onboarding' && _welcome != null) {
      _send('onboarding', 'welcome', _welcome);
      _welcome = null;
      _onboarding = true;
    }
    if (const {
      '/onboarding',
      '/openVault',
      '/selectFile',
      '/preferences',
      '/main',
    }.contains(screenName)) {
      _send('screen', screenName);
    }
  }

  @NonNls
  void trackTiming(@NonNls String variableName, int timeMs) {
    if (_starting && variableName == 'startup') {
      _startupMs = timeMs;
      return;
    }
    if (const {'startup', 'tryUnlockFile', 'saveFile'}.contains(variableName)) {
      _send('timing', variableName, switch (timeMs) {
        < 250 => 'under250ms',
        < 1000 => '250ms-1s',
        < 3000 => '1-3s',
        < 10000 => '3-10s',
        _ => '10sPlus',
      });
    }
  }

  @NonNls
  void _send(
    String category,
    String action, [
    String? outcome,
    int? count,
    String? chromeVersion,
  ]) {
    final client = _client;
    if (client == null) {
      if (_starting && _startupEvents.length < 24) {
        _startupEvents.add((category, action, outcome, count, chromeVersion));
      }
      return;
    }
    unawaited(
      _post(client, {
        ..._base,
        'e_c': category,
        'e_a': action,
        if (outcome != null) ...{'e_n': outcome},
        if (count != null) ...{'e_v': count.toString()},
        if (chromeVersion != null) ...{'dimension13': chromeVersion},
      }),
    );
  }

  @NonNls
  Future<void> _post(http.Client client, Map<String, String> fields) async {
    try {
      if (!await _canReport(client)) {
        return;
      }
      final request = http.Request('POST', _endpoint)
        ..followRedirects = false
        ..bodyFields = fields;
      await client
          .send(request)
          .then((response) => response.stream.drain<void>())
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // No retries, persistent queue, request logs or recursive error events.
    }
  }
}

abstract class AnalyticsEvents implements AnalyticsEventStubs {
  void trackOnboardingNew({
    @NonNls String category = 'onboarding', // NON-NLS
    @NonNls String action = 'click', // NON-NLS
    @NonNls String label = 'onboardingNewbie', // NON-NLS
  });

  void trackOnboardingExisting({
    @NonNls String category = 'onboarding', // NON-NLS
    @NonNls String action = 'click', // NON-NLS
    @NonNls String label = 'onboardingExisting', // NON-NLS
  });

  void trackActionPressed({@NonNls required String action});

  void trackCreateFileAt({
    required String cloudStorageId,
    @NonNls required String category,
  });

  void trackCreateFile();

  void trackOpenFile();

  void trackSelectEntry({EntrySelectionType? type});

  void trackCloseAllFiles({required int count});

  void trackLockAllFiles({required int count});

  void trackUserType({@NonNls String? userType});

  void trackCloseFile();

  /// weird case of empty password list.
  void trackPasswordListEmpty();

  void trackQuickUnlock(QuickUnlockResult result);

  void trackSave();

  void trackSaveConflict({required bool success});

  void trackAutofillMirror({required bool success});

  void trackDrawerOpen();

  @NonNls
  void trackAttachmentAction(
    @NonNls String action, {
    @NonNls String category = 'attachment',
  });

  @NonNls
  void trackAttachmentAdd(
    AttachmentAddType action,
    String ext,
    int value, {
    @NonNls String category = 'attachmentAdd',
  });

  @NonNls
  void trackCloudAuth(
    CloudAuthAction action, {
    String label = 'auth',
    String category = 'cloud',
  });

  @NonNls
  void trackGroupDelete(GroupDeleteResult result, {String category = 'group'});

  @NonNls
  void trackGroupCreate({String category = 'group'});

  @NonNls
  void trackPermanentlyDeleteEntry({
    String category = 'entry',
    String action = 'perm-delete',
    String label = 'confirm',
  });

  @NonNls
  void trackPermanentlyDeleteEntryCancel({
    String category = 'entry',
    String action = 'perm-delete',
    String label = 'cancel',
  });

  @NonNls
  void trackPermanentlyDeleteGroup({
    String category = 'group',
    String action = 'perm-delete',
    String label = 'confirm',
  });

  @NonNls
  void trackPermanentlyDeleteGroupCancel({
    String category = 'group',
    String action = 'perm-delete',
    String label = 'cancel',
  });

  @NonNls
  void trackPreferences({
    @NonNls required String setting,
    @NonNls required String to,
  }) => _trackPreferences(action: setting, to: to, category: 'preferences');

  void _trackPreferences({
    required String action,
    required String to,
    String? category,
  });

  void trackAutofillFilter({required bool matched});

  /// Saving a login or a new password from another app or a website.
  void trackAutofillSave({required bool success});

  void trackAutofillSelect();

  void trackTryUnlock({required TryUnlockResult action});

  @NonNls
  void trackCopyPassword({
    String category = 'copyClipboard',
    String action = 'swipe',
    String label = 'password',
  });

  @NonNls
  void trackCopyUsername({
    String category = 'copyClipboard',
    String action = 'swipe',
    String label = 'username',
  });

  @NonNls
  void trackEntryAction(EntryActionType label, {String action = 'entry'});

  void trackBackupBanner(BannerAction action);

  void trackAutofillBanner(BannerAction action);
}

enum UsageSetting {
  provider,
  chromePaired,
  passkeyProvider,
  offerSave,
  inlineSuggestions,
  previews,
}

enum IntegrationAction {
  passwordFill,
  codeFill,
  passkeySign,
  passkeyCreate,
  chromeFill,
  chromeCode,
  chromeSave,
  chromePasskeySign,
  chromePasskeyCreate,
}

enum IntegrationResult {
  submitted,
  cancelled,
  failed,
  saved,
  savedOnly,
  unavailable,
}

enum StorageOperation { choose, open, create, saveAs }

/// Count the integration, never the account, path or document provider URI.
enum StorageBackend {
  localOrPicker,
  url,
  authPassCloud,
  googleDrive,
  dropbox,
  oneDrive,
  webDav,
  other;

  /// For the [CloudStorageProvider.type], never the id of an account.
  @NonNls
  static StorageBackend cloud(String type) => switch (type) {
    'AuthPassCloudProvider' => authPassCloud,
    'GoogleDriveProvider' => googleDrive,
    'DropboxProvider' => dropbox,
    'OneDriveProvider' => oneDrive,
    'WebDavProvider' => webDav,
    _ => other,
  };

  static StorageBackend of(FileSource source) => switch (source) {
    FileSourceLocal() => localOrPicker,
    FileSourceUrl() => url,
    FileSourceCloudStorage() => cloud(source.provider.type),
    _ => other,
  };
}

/// What somebody does while creating their first vault, and with it later.
enum OnboardingStep {
  words,
  typeWords,
  ownPassword,
  quickUnlock,

  /// The page after creating a vault, which asks where to keep it.
  newVaultPlace,
  firstLogin,
  autofill,

  /// The form for it, and the pages after that.
  loginForm,
  autofillSetup,
  tryFilling,
  secondPlace,

  /// The page which offers AuthPass Cloud.
  placeChoice,
  cloudEmail,
  cloudLink,

  /// The page which says that AuthPass Cloud already has a vault. `done` is for
  /// opening that one, `cloud` for keeping both.
  placeExists,
  placeSaved,
  paper,

  /// Typing the master password from memory some days later.
  practise,
}

/// When to count how far somebody got with their first vault.
enum OnboardingCheck {
  after7days(7),
  after28days(28);

  const OnboardingCheck(this.days);

  final int days;
}

enum OnboardingOutcome {
  seen,
  done,

  /// Only after looking at the words again.
  doneWithHelp,

  /// Asked for other words.
  changed,

  /// Chose an own password instead.
  own,
  later,
  back,

  /// Which second place.
  cloud,
  other,
  copy,
  printed,
  failed,

  /// Doesn't want to be asked again.
  never,
}

enum BannerAction {
  shown,
  dismissed,
  saved,
}

enum EntryActionType {
  generateEmail,
  generatePassword,
  openUrl,
}

enum TryUnlockResult {
  success,
  invalidCredential,
  alreadyOpen,
  failure,
  invalidFileStructure,
}

enum QuickUnlockResult { success, empty, partial, canceled, failure }

enum GroupDeleteResult { deleted }

enum CloudAuthAction {
  authSend,
  authResend,
  authSuccess,
  authCanceled,
}

enum CloudVaultsFound { none, one, several, failed }

enum AttachmentAddType {
  success,
  canceled,
}

extension ContextEvents on BuildContext {
  AnalyticsEvents get events =>
      Provider.of<Analytics>(this, listen: false).events;
}

enum ErrorSource {
  flutter('errorFlutter'),
  dart('errorDart'),
  app('errorApp'),
  openLocalFile('openLocalFile');

  const ErrorSource(@NonNls this.eventAction);

  final String eventAction;
}
