import 'package:authpass/utils/platform.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('mac_autofill');

/// Where this macOS build shares databases with its AutoFill extension.
class MacAutofill {
  const MacAutofill({required this.appGroup, required this.container});

  /// Development builds have a group of their own, so the native side reads it
  /// from the build instead of `Env.autofillAppGroupIdentifier`.
  final String appGroup;

  /// Path of the folder of [appGroup].
  final String container;

  /// Seconds one Touch ID may be reused for. Zero asks every time. The
  /// extension accepts only these, see AutofillFiles.swift.
  static const reuseChoices = [0, 30, 60, 300];
  static const defaultReuseSeconds = 60;

  /// Null if there is no extension this Mac could use: on other platforms,
  /// before macOS 14, and in a build without it.
  @NonNls
  static Future<MacAutofill?> load([
    MethodChannel channel = const MethodChannel(
      'design.codeux.authpass/autofill_identities',
    ),
  ]) async {
    if (!AuthPassPlatform.isMacOS) {
      return null;
    }
    try {
      return switch (await channel.invokeMapMethod<String, Object?>(
        'macAutofill',
      )) {
        {'appGroup': final String group, 'container': final String path} =>
          MacAutofill(appGroup: group, container: path),
        _ => null,
      };
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e, stackTrace) {
      _logger.warning('Unable to look for the extension.', e, stackTrace);
      return null;
    }
  }
}
