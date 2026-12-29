import 'dart:ui' show PlatformDispatcher;

import 'package:authpass/utils/platform.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Only these coarse labels may leave the app. Never send plugin maps, device
/// names, machine identifiers, raw model codes or OS build strings.
class AnalyticsDevice {
  const AnalyticsDevice._({
    this.version = _unknown,
    this.maker = _unknown,
    this.family = _unknown,
    this.type = _unknown,
  });

  static const _unknown = 'unknown'; // NON-NLS

  final String version;
  final String maker;
  final String family;
  final String type;

  @NonNls
  Map<String, String> get dimensions => {
    'dimension9': version,
    'dimension10': maker,
    'dimension11': family,
    'dimension12': type,
  };

  @NonNls
  static String _version(String value) =>
      RegExp(
        r'^(\d{1,2}(?:\.\d{1,2})?)(?:\.\d{1,3})?$',
      ).firstMatch(value)?.group(1) ??
      'unknown';

  @NonNls
  static const _makers = {
    'samsung',
    'google',
    'motorola',
    'xiaomi',
    'oneplus',
    'huawei',
    'honor',
    'sony',
    'oppo',
    'vivo',
    'asus',
    'lenovo',
    'nokia',
    'fairphone',
    'nothing',
    'realme',
    'zte',
    'hmd',
    'lg',
  };

  @NonNls
  static AnalyticsDevice android({
    required String release,
    required String manufacturer,
    required String model,
    required double? shortestSide,
  }) {
    final maker = manufacturer.toLowerCase();
    final family = switch (maker) {
      'samsung' => _galaxy(model),
      'google'
          when RegExp(
            r'^Pixel [1-9]\d?a?(?: Pro)?(?: XL| Fold)?$',
          ).hasMatch(model) =>
        model,
      'google' when model == 'Pixel Tablet' => 'Pixel Tablet',
      'google' when model == 'Pixel Fold' => 'Pixel Fold',
      'xiaomi' when model.startsWith('Redmi') => 'Redmi',
      'xiaomi' when model.startsWith('POCO') => 'POCO',
      'motorola' when model.toLowerCase().startsWith('moto g') => 'Moto G',
      _ => 'other',
    };
    return AnalyticsDevice._(
      version: _version(release),
      maker: _makers.contains(maker) ? maker : 'other',
      family: family,
      type: switch (shortestSide) {
        null || <= 0 => 'unknown',
        >= 600 => 'tablet',
        _ => 'phone',
      },
    );
  }

  @NonNls
  static String _galaxy(String model) {
    final series = RegExp(
      r'^SM-([AM])(\d{2})\d[A-Z0-9]*(?:/DS)?$',
    ).firstMatch(model);
    if (series != null) {
      return 'Galaxy ${series[1]}${series[2]}';
    }
    return switch (model) {
      _ when model.startsWith('SM-S') => 'Galaxy S',
      _ when model.startsWith('SM-F') => 'Galaxy Z',
      _ when model.startsWith('SM-T') || model.startsWith('SM-X') =>
        'Galaxy Tab',
      _ => 'other',
    };
  }

  @NonNls
  static AnalyticsDevice apple({
    required String version,
    required String modelName,
    required bool mac,
  }) {
    final family = switch (modelName) {
      _ when mac =>
        const [
              'MacBook Pro',
              'MacBook Air',
              'MacBook',
              'Mac mini',
              'Mac Studio',
              'Mac Pro',
              'iMac',
            ].where(modelName.startsWith).firstOrNull ??
            'Mac',
      _
          when RegExp(
            r'^iPhone (?:[1-9]\d?[es]?|X[RS]?|SE)(?: Pro Max| Pro| Max| Plus| mini)?$',
          ).hasMatch(modelName) =>
        modelName,
      _ when modelName.startsWith('iPhone') => 'iPhone',
      _ when modelName.startsWith('iPad') => 'iPad',
      _ => 'unknown',
    };
    return AnalyticsDevice._(
      version: _version(version),
      maker: 'apple',
      family: family,
      type: mac
          ? 'desktop'
          : switch (family) {
              'iPad' => 'tablet',
              'unknown' => 'unknown',
              _ => 'phone',
            },
    );
  }

  @NonNls
  static Future<AnalyticsDevice> current() async {
    final info = DeviceInfoPlugin();
    try {
      if (AuthPassPlatform.isAndroid) {
        final device = await info.androidInfo;
        final display = PlatformDispatcher.instance.views.firstOrNull?.display;
        return AnalyticsDevice.android(
          release: device.version.release,
          manufacturer: device.manufacturer,
          model: device.model,
          shortestSide: display == null
              ? null
              : display.size.shortestSide / display.devicePixelRatio,
        );
      }
      if (AuthPassPlatform.isIOS) {
        final device = await info.iosInfo;
        return AnalyticsDevice.apple(
          version: device.systemVersion,
          modelName: device.modelName,
          mac: false,
        );
      }
      if (AuthPassPlatform.isMacOS) {
        final device = await info.macOsInfo;
        return AnalyticsDevice.apple(
          version: '${device.majorVersion}.${device.minorVersion}',
          modelName: device.modelName,
          mac: true,
        );
      }
      if (AuthPassPlatform.isWindows) {
        final device = await info.windowsInfo;
        return AnalyticsDevice._(
          version: device.majorVersion == 10 && device.buildNumber >= 22000
              ? '11'
              : _version(device.majorVersion.toString()),
          type: 'desktop',
        );
      }
      if (AuthPassPlatform.isLinux) {
        // Use the existing distribution and desktop dimensions. A kernel
        // build string can include local names and is not a distro version.
        return const AnalyticsDevice._(type: 'desktop');
      }
    } catch (_) {
      // Device metadata is optional.
    }
    return const AnalyticsDevice._();
  }
}
