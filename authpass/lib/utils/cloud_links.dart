import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('cloud_links');

/// Only for iOS: the links from emails for signing in which it hands to AuthPass
/// instead of the browser, see `CloudLinkChannel.swift`. Other systems, and links
/// with the scheme of AuthPass, go through `FilePickerState`.
class CloudLinks {
  CloudLinks({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  @NonNls
  static const _channelName = 'design.codeux.authpass/cloud_link';

  final MethodChannel _channel;

  /// Calls [open] for each link, also for the one which started AuthPass. They
  /// contain a code, so never log them.
  @NonNls
  Future<void> listen(void Function(Uri link) open) async {
    void take(Object? link) {
      if (link is String) {
        if (Uri.tryParse(link) case final uri?) {
          open(uri);
        }
      }
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') {
        take(call.arguments);
      }
    });
    try {
      take(await _channel.invokeMethod<String>('listen'));
    } on MissingPluginException {
      _logger.warning('The channel for links is not registered.');
    } on PlatformException catch (error) {
      _logger.warning('Unable to listen for links. ${error.code}');
    }
  }
}
