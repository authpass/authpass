import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/bloc/kdbx/file_content.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/utils/path_util.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:openapi_base/openapi_base.dart' show ApiUuid;

import 'main_app_util.dart';
import 'offline_storage_util.dart';
import 'test_util.dart';

const fakeCloudEmail = 'alex@example.com';

/// Somebody who can be signed in to AuthPass Cloud.
class FakeCloudAccount extends FakeMailCloud {
  FakeCloudAccount({required super.signedIn}) : super(available: true);

  String? email = fakeCloudEmail;
  bool signOutFails = false;

  /// The address waits for this.
  Future<void>? emailDelay;

  @override
  Future<String?> loadAccountEmail() async {
    await emailDelay;
    final email = this.email ?? (throw StateError('synthetic'));
    if (!_knowsEmail) {
      _knowsEmail = true;
      notifyListeners();
    }
    return email;
  }

  bool _knowsEmail = false;

  EmailChange? addressChange;

  /// Deleting the account waits for this.
  Future<void>? deleteDelay;

  /// The address changes, or the account closes, just before somebody stops it.
  bool isTooLate = false;
  AccountDeletion? deletion;

  @override
  CloudAccount? get account => switch (email) {
    final email? when _knowsEmail && tokenStatus == TokenStatus.confirmed =>
      CloudAccount(
        id: null,
        addresses: [email],
        addressChange: addressChange,
        deletion: deletion,
      ),
    _ => null,
  };

  @override
  Future<CloudAccount?> reloadAccount() async {
    await loadAccountEmail();
    return account;
  }

  /// Where codes went, and what for.
  final sentCodes = <String>[];

  /// The next email fails with this.
  Object? sendError;

  /// The next request to change the account fails with this.
  Object? changeError;

  CloudAccountCode _send(String what) {
    if (sendError case final error?) {
      throw error;
    }
    sentCodes.add(what);
    return CloudAccountCode(
      secret: what,
      length: 6,
      expiresAt: clock.now().add(const Duration(minutes: 10)),
    );
  }

  @override
  Future<CloudAccountCode> sendAccountCode(
    AccountCodeRequestPurpose purpose, {
    CloudAccountCode? before,
  }) async => _send(purpose.name);

  @override
  Future<CloudAccountCode> sendNewAddressCode(
    String email, {
    CloudAccountCode? before,
  }) async => _send(email);

  /// The code which works for everything.
  static const code = '482913';

  @override
  Future<CloudAccount?> changeAddress({
    required TypedCloudCode newAddress,
    TypedCloudCode? current,
  }) async {
    if (changeError case final error?) {
      throw error;
    }
    for (final (typed, isCurrentAddress) in [
      (newAddress, false),
      (current, true),
    ]) {
      if (typed != null && typed.code != code) {
        throw CloudAccountRefusedException(
          CloudAccountRefusal.wrongCode,
          isCurrentAddress: isCurrentAddress,
          triesLeft: 4,
        );
      }
    }
    if (current == null) {
      addressChange = changeTo(newAddress.sent.secret, isCurrentDevice: true);
    } else {
      email = newAddress.sent.secret;
    }
    notifyListeners();
    return account;
  }

  static EmailChange changeTo(
    String address, {
    bool isCurrentDevice = false,
    DateTime? requestedAt,
  }) {
    final at = requestedAt ?? clock.now();
    return EmailChange(
      address: address,
      requestedAt: at,
      changesAt: at.add(const Duration(days: 3)),
      system: EmailChangeSystem.android,
      isCurrentDevice: isCurrentDevice,
    );
  }

  @override
  Future<CloudAccount?> keepAddress() async {
    if (changeError case final error?) {
      throw error;
    }
    if (isTooLate) {
      email = addressChange!.address;
    }
    addressChange = null;
    notifyListeners();
    return account;
  }

  static AccountDeletion deletionAt(
    DateTime requestedAt, {
    bool isCurrentDevice = false,
  }) => AccountDeletion(
    requestedAt: requestedAt,
    closesAt: requestedAt.add(const Duration(days: 3)),
    system: AccountDeletionSystem.android,
    isCurrentDevice: isCurrentDevice,
  );

  @override
  Future<DateTime?> deleteAccount({TypedCloudCode? code}) async {
    await deleteDelay;
    if (changeError case final error?) {
      throw error;
    }
    if (code == null) {
      deletion = deletionAt(clock.now(), isCurrentDevice: true);
      notifyListeners();
      return null;
    }
    if (code.code != FakeCloudAccount.code) {
      throw const CloudAccountRefusedException(
        CloudAccountRefusal.wrongCode,
        triesLeft: 4,
      );
    }
    lastEmail = null;
    signedIn = false;
    return clock.now().add(const Duration(days: 7));
  }

  @override
  Future<CloudAccount?> keepAccount() async {
    if (changeError case final error?) {
      throw error;
    }
    if (isTooLate) {
      signedIn = false;
      throw const CloudAccountGoneException();
    }
    deletion = null;
    notifyListeners();
    return account;
  }

  @override
  Future<void> clearToken() async {
    if (signOutFails) {
      throw StateError('synthetic');
    }
    signedIn = false;
  }
}

/// The vaults which AuthPass Cloud has for a [FakeCloudAccount].
class FakeCloudVaults extends AuthPassCloudProvider {
  FakeCloudVaults(FakeMailCloud account)
    : super(helper: CloudStorageHelperMock()) {
    authPassCloudBloc = account;
  }

  @override
  final PathUtil pathUtil = MemoryPaths();

  List<FileInfo> vaults = [];
  List<AttachmentInfo> attachments = [];

  @override
  Future<List<AttachmentInfo>> listAttachments(
    Iterable<String> tokens,
  ) async => attachments;
  Object? error;

  /// The next answers wait for this.
  Future<void>? delay;
  int loads = 0;

  /// The devices which are signed in, this one first.
  late List<UserDevice> devices = [
    device(UserDeviceSystem.macos, isCurrent: true),
  ];

  static UserDevice device(
    UserDeviceSystem system, {
    DateTime? signedInAt,
    DateTime? lastUsedAt,
    bool isCurrent = false,
    bool withCode = false,
  }) => UserDevice(
    id: ApiUuid.secure(),
    system: system,
    appVersion: '2.0.0',
    signedInAt: signedInAt ?? DateTime(2027, 1, 12),
    lastUsedAt: lastUsedAt,
    isCurrent: isCurrent,
    withCode: withCode,
  );

  Object? devicesError;

  /// Signing out still works then.
  Object? listDevicesError;

  @override
  Future<List<UserDevice>> listDevices() async {
    await delay;
    if (devicesError ?? listDevicesError case final error?) {
      throw error;
    }
    return devices.toList();
  }

  /// The system of each device which was reported as lost.
  final lost = <UserDeviceSystem>[];

  @override
  Future<void> signOutDevices(
    Iterable<ApiUuid> ids, {
    bool isLost = false,
  }) async {
    if (devicesError case final error?) {
      throw error;
    }
    if (isLost) {
      lost.addAll([
        for (final device in devices) ...[
          if (ids.contains(device.id)) ...[device.system],
        ],
      ]);
    }
    devices.removeWhere((device) => ids.contains(device.id));
  }

  void add(String name, DateTime changedAt) => vaults.add(
    FileInfo(
      fileToken: 'synthetic ${vaults.length}',
      versionToken: 'synthetic',
      name: name,
      createdAt: changedAt,
      updatedAt: changedAt,
      size: 1,
      readOnly: false,
    ),
  );

  @override
  Future<List<FileInfo>> listVaults() async {
    loads++;
    final answer = vaults.toList();
    await delay;
    if (error case final error?) {
      throw error;
    }
    return answer;
  }

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async =>
      SearchResponse(
        (b) => b
          ..hasMore = false
          ..results.addAll(vaults.map((vault) => vault.toCloudStorageEntity())),
      );

  /// What each vault contains. Without it there is no connection.
  Uint8List? content;

  @override
  Future<FileContent> loadEntity(CloudStorageEntity file) async => FileContent(
    content ?? (throw StorageUnreachableException(displayName, 'synthetic')),
    {
      'name': file.name,
      'fileToken': file.id,
      'versionToken': contentVersion,
    },
  );

  /// Another one than in [vaults] is an older version.
  String contentVersion = 'synthetic';
}
