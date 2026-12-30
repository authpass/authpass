import 'dart:ffi';
import 'dart:io';

import 'package:authpass/env/_base.dart';
import 'package:authpass/utils/platform.dart';
import 'package:ffi/ffi.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('winsparkle_init');

@NonNls
const _appCastUrl = 'https://data.authpass.app/data/artifacts/appcast.xml';

typedef _StringSetter = Void Function(Pointer<Utf8>);
typedef _Details<T> =
    T Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Utf16>);

void Function()? _checkForUpdates;

@NonNls
Future<void> initWinSparkle(Env env) async {
  if (!AuthPassPlatform.isWindowsWinAutoUpdate || _checkForUpdates != null) {
    return;
  }
  try {
    final app = await env.getAppInfo();
    final dll = DynamicLibrary.open(
      path.join(path.dirname(Platform.resolvedExecutable), 'WinSparkle.dll'),
    );
    final check = dll.lookupFunction<Void Function(), void Function()>(
      'win_sparkle_check_update_with_ui',
    );
    using((arena) {
      // Neither background nor manual checks may run with a missing key or
      // an older DLL that cannot verify Ed25519 signatures.
      final setKey = dll
          .lookupFunction<
            Int32 Function(Pointer<Utf8>),
            int Function(Pointer<Utf8>)
          >('win_sparkle_set_eddsa_public_key');
      if (setKey(
            AuthPassPlatform.windowsUpdateKey.toNativeUtf8(allocator: arena),
          ) !=
          1) {
        throw StateError('WinSparkle rejected the update key');
      }
      dll.lookupFunction<_StringSetter, void Function(Pointer<Utf8>)>(
        'win_sparkle_set_appcast_url',
      )(_appCastUrl.toNativeUtf8(allocator: arena));
      dll.lookupFunction<_Details<Void>, _Details<void>>(
        'win_sparkle_set_app_details',
      )(
        'CodeUX.design'.toNativeUtf16(allocator: arena),
        app.appName.toNativeUtf16(allocator: arena),
        app.versionLabel.toNativeUtf16(allocator: arena),
      );
      dll.lookupFunction<
        Void Function(Pointer<Utf16>),
        void Function(Pointer<Utf16>)
      >(
        'win_sparkle_set_app_build_version',
      )(app.buildNumber.toString().toNativeUtf16(allocator: arena));
      dll.lookupFunction<Void Function(), void Function()>(
        'win_sparkle_init',
      )();
    });
    _checkForUpdates = check;
  } catch (e, stackTrace) {
    _logger.severe('Could not initialize WinSparkle.', e, stackTrace);
  }
}

void winSparkleCheckUpdate() {
  _checkForUpdates?.call();
}
