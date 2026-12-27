import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:authpass/cloud_storage/oauth_client.dart';
import 'package:meta/meta.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What a login page sends back when the user is done.
class OAuthAnswer {
  const OAuthAnswer(this.code, {this.files = const []});

  /// To be exchanged for tokens.
  final String code;

  /// The IDs of the files the user chose, if the page asked for that.
  final List<String> files;
}

/// Where the browser goes after the user signed in on a login page.
///
/// Others can send something there as well. Only an answer with the [state] of
/// this sign-in counts.
abstract class OAuthRedirect {
  /// Has to be part of the address of the sign-in page.
  final String state = _randomState();

  Uri get redirectUri;

  /// Waits until the user is done in the browser. Returns null if the user
  /// refused, or after [close].
  ///
  /// The browser shows [doneMessage] or [failedMessage], if AuthPass decides
  /// what it shows.
  Future<OAuthAnswer?> waitForAnswer({
    required String doneMessage,
    required String failedMessage,
  });

  /// Shows [page], for a redirect which doesn't use the browser. Tells whether
  /// that worked, which can take until the user is done. Null if the browser has
  /// to open it.
  Future<bool>? openPage(String page) => null;

  /// Stops listening, which also ends [waitForAnswer].
  Future<void> close();

  static String _randomState() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', ''); // NON-NLS
  }

  /// The parameters of [uri] if it belongs to this sign-in, null otherwise.
  @NonNls
  @protected
  Map<String, String>? parametersOfThisSignIn(Uri uri) {
    try {
      final parameters = uri.queryParameters;
      return parameters['state'] == state ? parameters : null;
    } on FormatException {
      // Not logged, because it quotes the address.
      return null;
    }
  }

  /// Returns null if the user refused, and throws for any other error.
  @NonNls
  @protected
  static OAuthAnswer? parseAnswer(Map<String, String> parameters) {
    final code = parameters['code'];
    if (code != null && code.isNotEmpty) {
      return OAuthAnswer(
        code,
        files: [
          for (final id in (parameters['picked_file_ids'] ?? '').split(
            ',',
          )) ...[
            if (_filePattern.hasMatch(id)) ...[id],
          ],
        ],
      );
    }
    final error = parameters['error'];
    if (error == 'access_denied') {
      return null;
    }
    throw OAuthTokenException(
      'The login server refused the sign-in'
      '${_errorPattern.hasMatch(error ?? '') ? ' ($error)' : ''}.',
    );
  }

  @NonNls
  static final _errorPattern = RegExp(r'^[a-z_]{1,64}$');

  @NonNls
  static final _filePattern = RegExp(r'^[A-Za-z0-9_-]{1,256}$');
}

/// Receives the answer through a link which opens AuthPass, for platforms on
/// which an app can't wait for the browser in the background.
class OAuthLinkRedirect extends OAuthRedirect {
  OAuthLinkRedirect(this.redirectUri);

  @override
  final Uri redirectUri;

  final _answer = Completer<OAuthAnswer?>();

  /// Call this with every link which opens AuthPass. Returns whether [link] was
  /// the answer to this sign-in.
  bool handleLink(Uri link) {
    final parameters = parametersOfThisSignIn(link);
    if (parameters == null || _answer.isCompleted) {
      return false;
    }
    try {
      _answer.complete(OAuthRedirect.parseAnswer(parameters));
    } on OAuthTokenException catch (e, stackTrace) {
      _answer.completeError(e, stackTrace);
    }
    return true;
  }

  @override
  Future<OAuthAnswer?> waitForAnswer({
    required String doneMessage,
    required String failedMessage,
  }) => _answer.future;

  @override
  Future<void> close() async {
    if (!_answer.isCompleted) {
      _answer.complete(null);
    }
  }
}
