import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:http/http.dart' show Client;
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('authpass.account_sign_in');

/// Access to a storage, which knows whose it is.
abstract interface class AccountClient implements Client {
  /// Null if the sign-in is from a version which didn't store that.
  abstract StorageAccount? account;

  /// What to store of the sign-in. Null if it doesn't last.
  String? toStored();
}

@NonNls
const _accountIdKey = 'accountId';
@NonNls
const _accountNameKey = 'account';

/// Whose sign-in it is, as a part of what is stored about it.
Map<String, String> accountToStored(StorageAccount? account) => {
  if (account != null) ...{
    _accountIdKey: account.identity,
    _accountNameKey: account.name,
  },
};

/// See [accountToStored]. Null for a sign-in of a version before 2.0.1.
StorageAccount? accountFromStored(Map<String, dynamic> stored) =>
    switch (stored) {
      {
        _accountIdKey: final String identity,
        _accountNameKey: final String name,
      } =>
        StorageAccount(identity: identity, name: name),
      _ => null,
    };

/// A storage which tells whose sign-in it is. AuthPass asks it right after
/// somebody signed in, and only uses a sign-in for the account it belongs to.
mixin AccountSignIn<CLIENT extends AccountClient>
    on CloudStorageProviderClientBase<CLIENT>
    implements CloudStorageWithAccounts {
  @override
  String? accountName;

  @override
  bool isOneOfSeveral = false;

  /// Asks the storage who the [client] is signed in as. Throws if it doesn't
  /// say.
  @protected
  Future<StorageAccount> accountOf(Client client);

  /// See [hasFile].
  @protected
  Future<bool> hasFileWith(Client client, Map<String, String?> fileInfo);

  @override
  Future<bool> hasFile(Map<String, String?> fileInfo) async =>
      await hasFileWith(await requireAuthenticatedClient(), fileInfo);

  /// How long somebody waits for the page to sign in, if the storage doesn't
  /// answer whose the sign-in from before was.
  static const _learnTimeout = Duration(seconds: 5);

  /// How often somebody got to a page to sign in, see [learnAccount].
  int _pages = 0;

  /// Who has to sign in. Null if nobody can find out, also if the encrypted
  /// storage doesn't work. Then the vaults have to tell whether it is the same
  /// account.
  @protected
  Future<StorageAccount?> knownAccount() async {
    final known = await _loadKnownAccount();
    _pages++;
    return known;
  }

  Future<StorageAccount?> _loadKnownAccount() async {
    for (final load in [
      () => learnAccount().timeout(_learnTimeout),
      () => helper.loadAccount(id),
    ]) {
      try {
        if (await load() case final known?) {
          return known;
        }
      } on Exception catch (e) {
        _logger.info('Unable to load an account (${e.runtimeType}).');
      }
    }
    return null;
  }

  /// Finds out whose the new [client] is, and returns whether it may be used for
  /// this account. Otherwise nothing may be stored. Asks if it isn't the one of
  /// [known].
  @protected
  Future<bool> isForThisAccount<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(
    PromptUserForCode<RESULT, DATA> prompt,
    CLIENT client, {
    required StorageAccount? known,
  }) async {
    final account = client.account = await accountOf(client);
    if (account.identity == known?.identity) {
      return true;
    }
    final answer = await promptUser<AccountPromptResult, AccountPromptData>(
      prompt as PromptUserForCode<AccountPromptResult, AccountPromptData>,
      AccountPromptData(
        SignedInAccount(
          account: account,
          signIn: client.toStored(),
          hasFile: (file) => hasFileWith(client, file),
        ),
        known: known,
      ),
    );
    if (answer?.isSame ?? false) {
      return true;
    }
    _logger.info('The sign-in is not for this account.');
    return false;
  }

  @override
  Future<String?> loadAccountName() async => (await learnAccount())?.name;

  @override
  Future<StorageAccount?> loadAccount() async {
    if (!await loadSavedAuth()) {
      return null;
    }
    return (await requireAuthenticatedClient()).account;
  }

  /// Versions before 2.0.1 didn't store whose sign-in it is.
  @override
  Future<StorageAccount?> learnAccount() async {
    if (await loadAccount() case final known?) {
      return known;
    }
    if (!isAuthenticated) {
      return null;
    }
    final client = await requireAuthenticatedClient();
    final pages = _pages;
    final account = await accountOf(client);
    if (!identical(client, signInMarker) || pages != _pages) {
      // Somebody signed out or in again in the meantime. Or is about to: then
      // Google Play services could already answer for the account which somebody
      // just chose.
      return await loadAccount();
    }
    client.account = account;
    // AutoFill on Android runs next to the app, which can have another sign-in
    // by now.
    if (client.toStored() case final signIn?
        when !AndroidPopupSession.isAutofill) {
      try {
        await helper.saveSignIn(id, signIn, account: account);
      } on Exception catch (e) {
        _logger.warning('Unable to store an account (${e.runtimeType}).');
      }
    }
    return account;
  }

  /// Whether AuthPass asked the storage whose sign-in it is. Once is enough, as
  /// it asks again after the next start.
  bool _hasAsked = false;

  /// Call it after a request which worked, as the sign-in can stop working any
  /// time. And without a sign-in which works, nobody can tell any more whose it
  /// was.
  @protected
  void learnAccountSoon() {
    final client = signInMarker;
    if (_hasAsked ||
        client is! AccountClient ||
        client.account != null ||
        AndroidPopupSession.isAutofill) {
      return;
    }
    _hasAsked = true;
    unawaited(
      learnAccount().then(
        (_) {},
        onError: (Object e) {
          _logger.info('Unable to find out the account (${e.runtimeType}).');
        },
      ),
    );
  }
}
