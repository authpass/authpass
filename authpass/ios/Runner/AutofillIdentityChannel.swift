import AuthenticationServices
import Foundation

#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

/// Publishes which credentials exist, so iOS and macOS can offer them.
///
/// Also compiled into the macOS app, see macos/add_autofill_target.rb.
///
/// The extension can answer "what matches this domain?" once it is asked — but
/// on iOS 18 and later nothing asks unless the domain already appears in
/// `ASCredentialIdentityStore`. The QuickType bar is built from this store, and
/// a provider that has registered nothing contributes no suggestions and never
/// gets `prepareCredentialList`. So this is not an optimisation; it is what
/// makes the extension reachable at all.
///
/// Deliberately in the app rather than the extension: only the app has the
/// unlocked database, and the store is written from the side that knows.
/// Nothing secret goes in — a service identifier, a username, and an opaque
/// record id, and for a passkey the credential id and user handle Apple asks
/// for. The password or key is fetched later, by the extension, from the
/// mirrored vault.
enum AutofillIdentityChannel {
  static let channelName = "design.codeux.authpass/autofill_identities"

  /// NSLog rather than os.Logger, from when the app deployed to iOS 13 and
  /// Logger (14+) did not exist. The floor is 15 now, so Logger would work —
  /// this just has not been worth churning. The extension uses it; it
  /// targets 17.
  private static func log(_ message: String) {
    NSLog("[autofill-identities] %@", message)
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: channelName, binaryMessenger: messenger)

    channel.setMethodCallHandler { call, result in
      switch call.method {
      #if os(macOS)
      case "macAutofill":
        result(macAutofill())
      case "collectOutcomes":
        let cache = provider.flatMap { AutofillOutcomes.shared(in: $0.folder) }
        result(cache?.collect(enabled: call.arguments as? Bool == true) ?? [:])
      #else
      case "appGroup":
        // The one this build was signed for, see Flutter/Autofill.xcconfig.
        result(Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup"))
      case "collectOutcomes":
        result(AutofillOutcomes.shared?.collect(enabled: call.arguments as? Bool == true) ?? [:])
      #endif
      case "analyticsDirectory":
        result(analyticsDirectory(parent: call.arguments as? String))
      case "openSettings":
        openSettings(result: result)
      case "isSupported":
        result(isSupported())
      case "state":
        state(result: result)
      case "requestEnable":
        requestEnable(result: result)
      case "replaceIdentities":
        replaceIdentities(call: call, result: result)
      case "removeVault":
        removeVault(call.arguments as? String, result: result)
      case "removeAll":
        removeAll(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // Keep the visitor ID out of backups and out of the shared AutoFill group.
  private static func analyticsDirectory(parent: String?) -> String? {
    guard let parent else { return nil }
    do {
      var folder = URL(fileURLWithPath: parent, isDirectory: true)
        .appendingPathComponent("analytics", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try folder.setResourceValues(values)
      return folder.path
    } catch {
      return nil
    }
  }

  /// `ASCredentialIdentityStore` exists from iOS 12, but this project targets
  /// the `ASCredentialRequest` era; anything older simply has no autofill.
  private static func isSupported() -> Bool {
    if #available(iOS 17.0, macOS 14.0, *) { return true }
    return false
  }

  #if os(macOS)
  /// The extension of this build and the folder of the app group both share, or
  /// nil if it has no extension or this Mac is too old for it.
  static var provider: (bundle: Bundle, group: String, folder: URL)? {
    guard isSupported(),
      let plugIns = Bundle.main.builtInPlugInsURL,
      let bundle = Bundle(url: plugIns.appendingPathComponent("AuthPassAutofill.appex")),
      let group = bundle.object(forInfoDictionaryKey: "AuthPassAppGroup") as? String,
      let folder = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return (bundle, group, folder)
  }

  private static func macAutofill() -> [String: String]? {
    provider.map { ["appGroup": $0.group, "container": $0.folder.path] }
  }
  #endif

  private static func openSettings(result: @escaping FlutterResult) {
    guard #available(iOS 17.0, macOS 14.0, *) else { return result(false) }
    ASSettingsHelper.openCredentialProviderAppSettings { error in
      if let error {
        log("could not open settings: \(error.localizedDescription)")
      }
      result(false)
    }
  }

  /// Whether the user has switched AuthPass on in Settings.
  ///
  /// Writes are silently dropped while it is off, so the app asks first and can
  /// tell the difference between "nothing to offer" and "not turned on".
  private static func state(result: @escaping FlutterResult) {
    ASCredentialIdentityStore.shared.getState { state in
      result([
        "enabled": state.isEnabled,
        "supportsIncrementalUpdates": state.supportsIncrementalUpdates,
      ])
    }
  }

  /// Asks the user to switch AuthPass on, and says whether it is on afterwards.
  ///
  /// The android side of this app has had `requestSetAutofillService` since
  /// forever, and this is the same gesture: a banner offers it, the system asks,
  /// the answer comes back. iOS only grew the in-app prompt in 18. On 17 the
  /// best there is deep links to the AutoFill page in Settings, which cannot
  /// report anything back — so it answers false, and the banner goes away on the
  /// next check instead, when the app is resumed.
  ///
  /// Apple asks for 10 seconds between calls to the prompt. Nothing here
  /// enforces that; the button is not reachable often enough to matter, and a
  /// refused prompt simply leaves the banner up.
  private static func requestEnable(result: @escaping FlutterResult) {
    if #available(iOS 18.0, macOS 15.0, *) {
      ASSettingsHelper.requestToTurnOnCredentialProviderExtension { enabled in
        log("prompt closed, enabled: \(enabled)")
        result(enabled)
      }
    } else {
      openSettings(result: result)
    }
  }

  private static func replaceIdentities(
    call: FlutterMethodCall, result: @escaping FlutterResult
  ) {
    guard
      let arguments = call.arguments as? [String: Any],
      let raw = arguments["identities"] as? [[String: Any]]
    else {
      result(
        FlutterError(
          code: "BAD_ARGUMENTS", message: "identities missing", details: nil))
      return
    }

    guard #available(iOS 17.0, macOS 14.0, *) else {
      result(false)
      return
    }

    let passwords: [any ASCredentialIdentity] = raw.compactMap { entry in
      guard
        let serviceIdentifier = entry["serviceIdentifier"] as? String,
        let user = entry["user"] as? String,
        let recordIdentifier = entry["recordIdentifier"] as? String
      else {
        return nil
      }
      return ASPasswordCredentialIdentity(
        serviceIdentifier: ASCredentialServiceIdentifier(
          identifier: serviceIdentifier, type: .domain),
        user: user,
        recordIdentifier: recordIdentifier)
    }
    let passkeys: [any ASCredentialIdentity] = (arguments["passkeys"] as? [[String: Any]] ?? [])
      .compactMap { entry in
        guard
          let relyingParty = entry["relyingParty"] as? String,
          let user = entry["user"] as? String,
          let credentialID = entry["credentialId"] as? FlutterStandardTypedData,
          let userHandle = entry["userHandle"] as? FlutterStandardTypedData,
          let recordIdentifier = entry["recordIdentifier"] as? String
        else {
          return nil
        }
        return ASPasskeyCredentialIdentity(
          relyingPartyIdentifier: relyingParty,
          userName: user,
          credentialID: credentialID.data,
          userHandle: userHandle.data,
          recordIdentifier: recordIdentifier)
      }
    var codes: [any ASCredentialIdentity] = []
    if #available(iOS 18.0, macOS 15.0, *) {
      codes = (arguments["codes"] as? [[String: Any]] ?? []).compactMap { entry in
        guard
          let serviceIdentifier = entry["serviceIdentifier"] as? String,
          let label = entry["label"] as? String,
          let recordIdentifier = entry["recordIdentifier"] as? String
        else {
          return nil
        }
        return ASOneTimeCodeCredentialIdentity(
          serviceIdentifier: ASCredentialServiceIdentifier(
            identifier: serviceIdentifier, type: .domain),
          label: label,
          recordIdentifier: recordIdentifier)
      }
    }
    // One list, because replacing removes everything that is not in it.
    let identities = passwords + codes + passkeys

    // Replace rather than save: replacing is the only way an entry the user
    // deleted stops being offered. Incremental saves would leave removed
    // credentials behind forever.
    func replace(keeping kept: [any ASCredentialIdentity]) {
      ASCredentialIdentityStore.shared.replaceCredentialIdentities(identities + kept) {
        success, error in
        if let error {
          log("replace failed: \(error.localizedDescription)")
          result(
            FlutterError(
              code: "STORE_FAILED", message: error.localizedDescription,
              details: nil))
          return
        }
        log(
          "published \(passwords.count) passwords, \(codes.count) codes and \(passkeys.count) passkeys, kept \(kept.count)")
        result(success)
      }
    }

    // Locked vaults: the app cannot read their entries, so it cannot send them.
    let keep = arguments["keep"] as? [String] ?? []
    guard !keep.isEmpty, #available(iOS 17.4, macOS 14.4, *) else {
      replace(keeping: [])
      return
    }
    Task { @MainActor in
      let published = await ASCredentialIdentityStore.shared.credentialIdentities(
        forService: nil, credentialIdentityTypes: [])
      replace(keeping: published.filter { isOf(keep, $0) })
    }
  }

  /// Whether `identity` was published for one of `vaults`, see
  /// `recordIdentifier` in autofill_identities.dart.
  @available(iOS 17.0, macOS 14.0, *)
  private static func isOf(_ vaults: [String], _ identity: any ASCredentialIdentity) -> Bool {
    vaults.contains { identity.recordIdentifier?.hasPrefix("\($0):") == true }
  }

  /// Removes what was published for one vault, which can be locked.
  ///
  /// Answers false where the store cannot be read, or if it failed.
  private static func removeVault(_ fileUuid: String?, result: @escaping FlutterResult) {
    guard let fileUuid, !fileUuid.isEmpty else {
      result(FlutterError(code: "BAD_ARGUMENTS", message: "vault missing", details: nil))
      return
    }
    guard #available(iOS 17.4, macOS 14.4, *) else { return result(false) }
    Task { @MainActor in
      let store = ASCredentialIdentityStore.shared
      let published = await store.credentialIdentities(
        forService: nil, credentialIdentityTypes: [])
      let own = published.filter { isOf([fileUuid], $0) }
      do {
        if !own.isEmpty {
          try await store.removeCredentialIdentities(own)
        }
        log("removed \(own.count) of \(published.count) suggestions")
        result(true)
      } catch {
        log("remove failed: \(error.localizedDescription)")
        result(false)
      }
    }
  }

  private static func removeAll(result: @escaping FlutterResult) {
    ASCredentialIdentityStore.shared.removeAllCredentialIdentities { success, error in
      if let error {
        result(
          FlutterError(
            code: "STORE_FAILED", message: error.localizedDescription,
            details: nil))
        return
      }
      result(success)
    }
  }
}
