import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.oauth_loopback');

/// Receives the answer of a sign-in in the browser on this computer, as
/// described in RFC 8252, section 7.3.
///
/// Any program on this computer can send requests here, and so can any website
/// the user has open. Only a request with the [state] of this sign-in counts.
/// All others are refused and don't end it.
class OAuthLoopbackRedirect extends OAuthRedirect {
  OAuthLoopbackRedirect._(this._server)
    : redirectUri = Uri(
        scheme: 'http', // NON-NLS
        host: _server.address.address,
        port: _server.port,
      );

  /// Listens on a free port which only this computer can reach.
  static Future<OAuthLoopbackRedirect> bind() async => OAuthLoopbackRedirect._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );

  final HttpServer _server;

  @override
  final Uri redirectUri;

  @NonNls
  @override
  Future<OAuthAnswer?> waitForAnswer({
    required String doneMessage,
    required String failedMessage,
  }) async {
    try {
      await for (final request in _server) {
        final parameters = _parametersOfThisSignIn(request);
        if (parameters == null) {
          _logger.fine('Refusing a request which is not part of the sign-in.');
          unawaited(_respond(request, HttpStatus.notFound, null));
          continue;
        }
        OAuthAnswer? answer;
        try {
          answer = OAuthRedirect.parseAnswer(parameters);
        } finally {
          await _respond(
            request,
            HttpStatus.ok,
            answer == null ? failedMessage : doneMessage,
          );
        }
        return answer;
      }
      return null;
    } finally {
      await close();
    }
  }

  @override
  Future<void> close() => _server.close();

  @NonNls
  Map<String, String>? _parametersOfThisSignIn(HttpRequest request) {
    if (request.method != 'GET' || request.uri.path != '/') {
      return null;
    }
    return parametersOfThisSignIn(request.uri);
  }

  @NonNls
  Future<void> _respond(
    HttpRequest request,
    int statusCode,
    String? message,
  ) async {
    try {
      final response = request.response
        ..statusCode = statusCode
        ..persistentConnection = false;
      response.headers
        ..contentType = ContentType.html
        ..set(HttpHeaders.cacheControlHeader, 'no-store')
        ..set('Referrer-Policy', 'no-referrer')
        ..set('Content-Security-Policy', "default-src 'none'");
      if (message != null) {
        final text = const HtmlEscape().convert(message);
        response.write(
          '<!DOCTYPE html><html><head><meta charset="utf-8">'
          '<meta name="viewport" content="width=device-width">'
          '<title>AuthPass</title></head>'
          '<body><h1>AuthPass</h1><p dir="auto">$text</p></body></html>',
        );
      }
      await response.close();
    } on IOException catch (e) {
      // The browser went away. It got the page or it did not, the sign-in
      // itself is not affected.
      _logger.fine('Unable to answer the browser (${e.runtimeType}).');
    }
  }
}
