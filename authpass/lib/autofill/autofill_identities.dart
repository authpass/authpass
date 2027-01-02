import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_passkey/passkey.dart';
import 'package:authpass_passkey/waiting_passkey.dart';
import 'package:authpass_totp/fillable_code.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('autofill_identities');

/// Tells iOS and macOS which credentials exist, so they can offer them.
///
/// On iOS 18 and later the QuickType bar is built from
/// `ASCredentialIdentityStore`, and a provider that has registered nothing is
/// never asked for anything — `prepareCredentialList` is not called and the
/// extension appears broken. Publishing here is what makes it reachable.
///
/// Only a domain, a username and an opaque record id leave the app, and for a
/// passkey also its credential id and user handle, which the system needs to
/// find the right one. The password, the private key and the seed of a one-time
/// code (TOTP) stay in the vault and are read by the extension when a row is
/// actually picked. So does a username
/// which is protected in the vault: the title or the website stands in for it.
class AutofillIdentities {
  AutofillIdentities({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  @NonNls
  static const _channelName = 'design.codeux.authpass/autofill_identities';

  final MethodChannel _channel;

  @NonNls
  Future<Map<String, Object?>?> collectOutcomes(bool enabled) =>
      _channel.invokeMapMethod<String, Object?>('collectOutcomes', enabled);

  /// Private to the app and excluded from backup on both Apple platforms.
  @NonNls
  Future<String?> analyticsDirectory(String parent) =>
      _channel.invokeMethod<String>('analyticsDirectory', parent);

  /// The app group which this iOS build shares with its extension, or null if it
  /// has none. It comes from the build and not from the `Env`, because
  /// development builds have their own, whichever `Env` they use.
  @NonNls
  Future<String?> appGroup() => _channel.invokeMethod<String>('appGroup');

  /// Record id the extension gets back when the user picks a suggestion.
  ///
  /// Carries the file as well as the entry: the extension holds several vaults
  /// open and an entry uuid alone would not say which one to look in.
  @NonNls
  static String recordIdentifier(String fileUuid, String entryUuid) =>
      '$fileUuid:$entryUuid';

  /// The two halves of [recordIdentifier], or null if it is not one of ours.
  static ({String fileUuid, String entryUuid})? parseRecordIdentifier(
    String value,
  ) {
    final separator = value.indexOf(':');
    if (separator <= 0 || separator == value.length - 1) {
      return null;
    }
    return (
      fileUuid: value.substring(0, separator),
      entryUuid: value.substring(separator + 1),
    );
  }

  /// Set on macOS once it is known that this build has an extension.
  MacAutofill? macAutofill;

  bool get _isAvailable => AuthPassPlatform.isIOS || macAutofill != null;

  /// Publishes every entry of every enabled vault, replacing what was there.
  ///
  /// Replace rather than merge, because an entry the user deleted has to stop
  /// being offered.
  ///
  /// [keep] are the uuids of the vaults which are still offered, but locked, so
  /// nobody can read their entries. What was published for them stays. iOS
  /// before 17.4 and macOS before 14.4 cannot do that and drop it.
  ///
  /// [waiting] are the new passkeys which the extension created for these vaults
  /// and which are not in them yet.
  Future<void> publish(
    Map<String, KdbxFile> filesByUuid, {
    Map<String, List<KdbxEntry>> waiting = const {},
    Set<String> keep = const {},
  }) async {
    if (!_isAvailable) {
      return;
    }
    final identities = <Map<String, String>>[];
    final codes = <Map<String, String>>[];
    final passkeys = <Map<String, Object>>[];
    for (final file in filesByUuid.entries) {
      // A vault the extension cannot open must not be advertised. Only kdbx4
      // exposes a transformed key, and without one AutofillMirror refuses to
      // mirror the file — so publishing its entries would offer the user a
      // suggestion that can only fail once they tap it.
      if (file.value.transformedKeyCredentials == null) {
        _logger.fine(
          'Not publishing identities for ${file.key}: no transformed key.',
        );
        continue;
      }
      for (final entry in file.value.body.rootGroup.getAllEntries()) {
        // Deleted entries stay in the file until the bin is emptied. Offering
        // them would resurrect passwords the user believes they threw away.
        if (entry.isInRecycleBin()) {
          continue;
        }
        // AutoFill rule: protected-names (docs/autofill/rules.md)
        final user = entry.hasHiddenUsername
            ? entry.shownTitle
            : entry.shownUsername ?? ''; // NON-NLS
        if (!KdbxPasskey.isWithoutPassword(entry) &&
            !isTokenWithoutPassword(entry)) {
          for (final host in _hostsOf(entry)) {
            identities.add({
              'serviceIdentifier': host, // NON-NLS
              'user': user ?? host, // NON-NLS
              'recordIdentifier': recordIdentifier(
                file.key,
                entry.uuid.uuid,
              ), // NON-NLS
            });
          }
        }
        if (fillableToken(entry) != null) {
          final record = recordIdentifier(file.key, entry.uuid.uuid);
          final name = [
            user,
            entry.shownTitle,
          ].nonNulls.where((name) => name.isNotEmpty).firstOrNull;
          for (final host in _hostsOf(entry)) {
            codes.add({
              'serviceIdentifier': host, // NON-NLS
              'label': name ?? host, // NON-NLS
              'recordIdentifier': record, // NON-NLS
            });
          }
        }
        final passkey = _passkeyIdentity(file.key, entry);
        if (passkey != null) {
          passkeys.add(passkey);
        }
      }
      for (final entry in waiting[file.key] ?? const <KdbxEntry>[]) {
        final passkey = _passkeyIdentity(file.key, entry);
        if (passkey != null && !WaitingPasskey.isIn(file.value, entry)) {
          passkeys.add(passkey);
        }
      }
    }
    try {
      await _channel.invokeMethod<bool>('replaceIdentities', {
        'identities': identities,
        'codes': codes, // NON-NLS
        'passkeys': passkeys, // NON-NLS
        'keep': keep.toList(), // NON-NLS
      });
      _logger.fine(
        'published ${identities.length} passwords, ${codes.length} codes and '
        '${passkeys.length} passkeys for autofill.',
      );
    } on PlatformException catch (e, stackTrace) {
      // Never fatal: failing to advertise a credential costs a suggestion, not
      // the user's data, and the surrounding operation is opening or saving a
      // database.
      _logger.warning('Unable to publish autofill identities.', e, stackTrace);
    }
  }

  /// Null if the entry has no passkey, or a damaged one that cannot sign in.
  @NonNls
  static Map<String, Object>? _passkeyIdentity(
    String fileUuid,
    KdbxEntry entry,
  ) {
    final Passkey? passkey;
    try {
      passkey = KdbxPasskey.read(entry);
    } catch (_) {
      // It must not hold back the other suggestions.
      return null;
    }
    if (passkey == null) {
      return null;
    }
    return {
      'relyingParty': passkey.relyingParty,
      'user': KdbxPasskey.suggestionName(
        entry,
        fallback: entry.shownTitle ?? passkey.relyingParty,
      ),
      'credentialId': passkey.credentialId,
      'userHandle': passkey.userHandle,
      'recordIdentifier': recordIdentifier(fileUuid, entry.uuid.uuid),
    };
  }

  /// Whether the user has switched AuthPass on as a credential provider.
  ///
  /// Null when the question does not apply — not iOS, or the platform side
  /// could not answer. Callers use that to say nothing rather than to guess,
  /// because "we could not ask" and "it is off" want different behaviour.
  Future<bool?> isEnabled() async {
    if (!_isAvailable) {
      return null;
    }
    try {
      final state = await _channel.invokeMapMethod<String, Object?>('state');
      return state?['enabled'] as bool?; // NON-NLS
    } on PlatformException catch (e, stackTrace) {
      _logger.warning('Unable to read the autofill state.', e, stackTrace);
      return null;
    }
  }

  /// Asks iOS to turn AuthPass on, and reports whether it now is.
  ///
  /// iOS 18 asks in place. Earlier it can only open Settings, and then this
  /// answers false whatever the user does there — ask [isEnabled] again once
  /// the app is resumed rather than trusting this.
  Future<bool> requestEnable() async {
    if (!_isAvailable) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('requestEnable') ?? false;
    } on PlatformException catch (e, stackTrace) {
      _logger.warning('Unable to request autofill be enabled.', e, stackTrace);
      return false;
    }
  }

  /// Opens the page of System Settings which turns AuthPass on or off.
  Future<void> openSettings() async {
    if (!_isAvailable) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('openSettings'); // NON-NLS
    } on PlatformException catch (e, stackTrace) {
      _logger.warning('Unable to open the autofill settings.', e, stackTrace);
    }
  }

  /// Removes what was published for one vault, which does not have to be open,
  /// and leaves the others alone.
  ///
  /// False if that failed. iOS before 17.4 and macOS before 14.4 cannot do it,
  /// so there only [publish] is left.
  @NonNls
  Future<bool> removeVault(String fileUuid) async {
    if (!_isAvailable) {
      return true;
    }
    try {
      return await _channel.invokeMethod<bool>('removeVault', fileUuid) ??
          false;
    } on Exception catch (e, stackTrace) {
      _logger.warning('Unable to remove autofill identities.', e, stackTrace);
      return false;
    }
  }

  Future<void> removeAll() async {
    if (!_isAvailable) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('removeAll');
    } on PlatformException catch (e, stackTrace) {
      _logger.warning('Unable to clear autofill identities.', e, stackTrace);
    }
  }

  /// Every host this entry claims, deduplicated.
  ///
  /// iOS matches a service identifier against the page's domain itself, so it
  /// wants hosts rather than full urls — and it does its own registrable-domain
  /// widening, which is why `KP2A_URL` extras are published individually rather
  /// than collapsed.
  static Iterable<String> _hostsOf(KdbxEntry entry) {
    final hosts = <String>{};
    for (final url in entry.autofillUrls) {
      // As in CredentialMatcher.match, an Android package is never a website.
      if (CredentialMatcher.applicationOf(url) != null) {
        continue;
      }
      final host = CredentialMatcher.hostOf(url);
      if (host != null) {
        hosts.add(host);
      }
    }
    return hosts;
  }
}
