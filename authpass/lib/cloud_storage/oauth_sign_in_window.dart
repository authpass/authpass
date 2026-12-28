import 'dart:async';

import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.oauth_sign_in_window');

/// Shows the sign-in page in the window iOS has for that, see
/// `SignInWindowChannel.swift`. It opens over AuthPass and closes by itself.
///
/// If that fails, the user can still open the page in a browser. The link at
/// the end then opens AuthPass.
class OAuthSignInWindow extends OAuthLinkRedirect {
  OAuthSignInWindow(super.redirectUri);

  @NonNls
  static const _channel = MethodChannel(
    'design.codeux.authpass/sign_in_window',
  );

  var _isOpen = false;

  @NonNls
  @override
  Future<bool> openPage(String page) async {
    _isOpen = true;
    try {
      final link = await _channel.invokeMethod<String>('open', {
        'page': page,
        'scheme': redirectUri.scheme,
      });
      _isOpen = false;
      if (link == null || !handleLink(Uri.parse(link))) {
        // The user closed the window.
        await close();
      }
      return true;
    } on PlatformException catch (e) {
      _logger.warning('Unable to open the sign-in window (${e.code}).');
    } on MissingPluginException {
      _logger.warning('There is no sign-in window.');
    } finally {
      _isOpen = false;
    }
    return false;
  }

  @NonNls
  @override
  Future<void> close() async {
    await super.close();
    if (_isOpen) {
      _isOpen = false;
      try {
        await _channel.invokeMethod<void>('close');
      } on PlatformException catch (e) {
        _logger.warning('Unable to close the sign-in window (${e.code}).');
      }
    }
  }
}
