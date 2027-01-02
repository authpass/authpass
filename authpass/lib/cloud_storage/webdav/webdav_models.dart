import 'dart:convert';

import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:json_annotation/json_annotation.dart';

// TODO: remove the following when migrating to nnbd
//       (info: 'nullable' is deprecated and shouldn't be used. Has no effect.)
// ignore_for_file: deprecated_member_use

part 'webdav_models.g.dart';

@JsonSerializable(nullable: false)
class UserNamePasswordCredentials {
  UserNamePasswordCredentials({
    required String baseUrl,
    required this.username,
    required this.password,
    this.moves,
  }) : baseUrl = _ensureEndsWithSlash(baseUrl);
  factory UserNamePasswordCredentials.fromJson(Map<String, dynamic> json) =>
      _$UserNamePasswordCredentialsFromJson(json);
  Map<String, dynamic> toJson() => _$UserNamePasswordCredentialsToJson(this);

  final String baseUrl;
  final String? username;
  final String? password;

  /// See [StorageAccount.moves]. They are next to [baseUrl], because both have to
  /// change at once. Null if there are none.
  @JsonKey(includeIfNull: false)
  final List<StorageMove>? moves;

  UserNamePasswordCredentials withMoves(List<StorageMove>? moves) =>
      UserNamePasswordCredentials(
        baseUrl: baseUrl,
        username: username,
        password: password,
        moves: moves == null || moves.isEmpty ? null : moves,
      );

  /// Who this is. Null if [baseUrl] has no host, so that it can't work.
  StorageAccount? get account {
    // An address can contain a password.
    final uri = Uri.tryParse(
      baseUrl,
    )?.replace(userInfo: CharConstants.empty);
    if (uri == null || uri.host.isEmpty) {
      return null;
    }
    return StorageAccount(
      // [Uri] already has the scheme and host in lower case, and leaves out the
      // usual port. [baseUrl] always ends with a slash, and more than one makes
      // no difference either.
      identity: json.encode([
        uri.normalizePath().toString().replaceFirst(
          _trailingSlashes,
          Nls.SLASH,
        ),
        username ?? CharConstants.empty,
      ]),
      name: uri.host,
      user: username,
      address: uri.toString(),
      moves: moves ?? const [],
    );
  }

  static final _trailingSlashes = RegExp(r'/+$');

  static String _ensureEndsWithSlash(String baseUrl) {
    if (baseUrl.endsWith(Nls.SLASH)) {
      return baseUrl;
    }
    return baseUrl + Nls.SLASH;
  }
}

@JsonSerializable(nullable: false)
class WebDavFileMetadata {
  WebDavFileMetadata({
    required this.etag,
  });
  factory WebDavFileMetadata.fromJson(Map<String, dynamic> json) =>
      _$WebDavFileMetadataFromJson(json);
  Map<String, dynamic> toJson() => _$WebDavFileMetadataToJson(this);

  final String? etag;
}
