import 'dart:async';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Development-only liveness check. No entry, file identity or field data.
class AndroidEngineProbe {
  AndroidEngineProbe(KdbxBloc bloc) {
    _channel.setMethodCallHandler((call) async {
      const ping = 'ping'; // NON-NLS
      if (call.method != ping) {
        throw MissingPluginException();
      }
      return [
        call.arguments as int,
        WidgetsBinding.instance.lifecycleState?.name,
        bloc.openedFiles.length > 0,
      ];
    });
    _subscription = bloc.openedFilesChanged
        .map((files) => files.length > 0)
        .distinct()
        .listen((open) {
          unawaited(_channel.invokeMethod<void>('ready', open)); // NON-NLS
        });
  }

  static const _channel = OptionalMethodChannel(
    'app.authpass/autofill_probe/v1', // NON-NLS
  );
  late final StreamSubscription<bool> _subscription;

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_subscription.cancel());
  }
}
