import Flutter
import Foundation
import LocalAuthentication
import os

/// Everything the extension can see of the app: the manifest and mirrored
/// vaults in the shared container, and the cached transformed keys in the
/// shared keychain group.
///
/// The extension reads; the app writes. Nothing here can open a vault the app
/// has not already mirrored and cached a key for. The one exception are new
/// passkeys, see `storeNewPasskey`.
enum AutofillVaultStore {
  /// The group this build was signed for, see Flutter/Autofill.xcconfig.
  /// Development builds have their own. Without one this throws, and must never
  /// use the group of another build instead.
  ///
  /// Doubles as the keychain access group — an app group identifier is a valid
  /// `kSecAttrAccessGroup` and needs no team prefix.
  private static func appGroup() throws -> String {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup") as? String,
      !group.isEmpty
    else {
      throw StoreError.noContainer
    }
    return group
  }

  static let manifestFileName = "autofill_manifest.json"

  /// `biometric_storage`'s own service name, and the account it files our keys
  /// under. Both have to match the plugin exactly or the lookup silently finds
  /// nothing — see deps/biometric_storage BiometricStorageImpl.baseQuery.
  private static let keychainService = "flutter_biometric_storage"
  /// One item per revision. Legacy accounts use the file UUID.
  private static let keychainAccountPrefix = "AutofillTransformedKeys_"

  private static let logger = Logger(
    subsystem: "design.codeux.authpass", category: "autofill")

  /// A vault the extension can actually open: mirrored on disk *and* holding a
  /// cached key.
  struct Vault {
    let fileUuid: String
    let name: String
    let path: String
    let transformedKey: Data
    let kdfFingerprint: String
    /// New passkeys which the app has not added to this vault yet.
    let waiting: [NewPasskeyFile]

    /// The shape `openVaults` expects on the Dart side.
    var channelArguments: [String: Any] {
      [
        "fileUuid": fileUuid,
        "name": name,
        "path": path,
        "transformedKey": FlutterStandardTypedData(bytes: transformedKey),
        "kdfFingerprint": kdfFingerprint,
        "waiting": waiting.map {
          ["path": $0.path, "secret": FlutterStandardTypedData(bytes: $0.secret)]
        },
      ]
    }
  }

  /// One new passkey, encrypted with a key of its own.
  struct NewPasskeyFile {
    let path: String
    let secret: Data
  }

  enum StoreError: Error {
    /// The entitlement is missing, or the app has never run.
    case noContainer
    /// Nothing has been enabled for autofill yet.
    case noVaults
    /// The app kept publishing a new revision during the extension's read.
    case mirrorChanging
    /// The user dismissed Face ID, or it failed. Distinct from every other
    /// error because it is not a fault: the right response is to say nothing
    /// went wrong, rather than "AuthPass could not read your databases".
    case cancelled
    /// Face ID ended without recognizing the user. Trying again may work.
    case notRecognized(String)
    /// Biometry is locked out after too many failures. Separate because the
    /// user can fix it — one passcode unlock at the system level — and a
    /// message blaming the databases sends them to look in the wrong place.
    ///
    /// Carries the biometry's own name, because the message says it out loud
    /// and this extension runs on Touch ID hardware too.
    case biometryLockout(String)
    /// No biometrics enrolled, so the cached keys are unreachable on this
    /// device. Also fixable, and also not about the databases.
    case biometryNotEnrolled
    /// A new passkey could not be stored.
    case notStored
  }

  /// One manifest entry plus whether a key for it exists — established without
  /// reading the key, so without authenticating.
  struct VaultStatus {
    let fileUuid: String
    let name: String
    let hasKey: Bool
    /// Whether the app can add a new passkey to this vault.
    let canTakePasskeys: Bool
  }

  static func containerUrl() throws -> URL {
    guard
      let url = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: try appGroup())
    else {
      throw StoreError.noContainer
    }
    return url
  }

  /// Opens a manifest snapshot with one biometric prompt. If the app replaces
  /// the manifest while Dart opens the vault paths, retry on the new snapshot
  /// with the same authenticated context.
  @MainActor
  static func withVaults(
    reason: String, _ open: ([Vault]) async throws -> Void
  ) async throws -> Bool {
    let container = try containerUrl()
    let decoder = JSONDecoder()
    let initial = try decoder.decode(Manifest.self, from: manifestData(in: container))
    guard !initial.entries.isEmpty else { return false }
    let context = try await authenticate(reason: reason)

    for _ in 0..<3 {
      let data = try manifestData(in: container)
      let manifest = try decoder.decode(Manifest.self, from: data)
      let vaults = vaults(in: container, manifest: manifest, keys: try cachedKeys(context))
      if !vaults.isEmpty {
        try await open(vaults)
      }
      if try data == manifestData(in: container) {
        return !vaults.isEmpty
      }
    }
    throw StoreError.mirrorChanging
  }

  /// The vaults worth handing to Dart, in manifest order.
  ///
  /// A vault with no cached key is skipped rather than failing the lookup: the
  /// user may have enabled autofill for one database and not another, and the
  /// ones that do work should still be offered.
  private static func vaults(
    in container: URL, manifest: Manifest, keys: [String: CachedKey]
  ) -> [Vault] {
    manifest.entries.compactMap { entry in
      guard let key = keys[entry.keyId] else {
        logger.info("no cached key for \(entry.fileUuid, privacy: .public)")
        return nil
      }
      // The app rotates the kdf salt on every save, so a key cached against an
      // older revision cannot open the current file. Dart would report
      // STALE_KEY; catching it here saves reading and decrypting first.
      guard key.kdfFingerprint == entry.kdfFingerprint else {
        logger.info("stale key for \(entry.fileUuid, privacy: .public)")
        return nil
      }
      guard let transformedKey = Data(base64Encoded: key.transformedKey) else {
        return nil
      }
      return Vault(
        fileUuid: entry.fileUuid,
        name: entry.name,
        path: container.appendingPathComponent(entry.fileName).path,
        transformedKey: transformedKey,
        kdfFingerprint: key.kdfFingerprint,
        waiting: newPasskeys(in: container, fileUuid: entry.fileUuid)
      )
    }
  }

  /// What the Settings screen shows: every mirrored vault, and whether a key
  /// for it exists. Never prompts — see [hasKey].
  static func statuses() throws -> [VaultStatus] {
    let data = try manifestData(in: containerUrl())
    let manifest = try JSONDecoder().decode(Manifest.self, from: data)
    return try manifest.entries.map {
      VaultStatus(
        fileUuid: $0.fileUuid,
        name: $0.name,
        hasKey: try hasKey($0.keyId),
        canTakePasskeys: $0.canTakePasskeys ?? false
      )
    }
  }

  private static func manifestData(in container: URL) throws -> Data {
    let manifestUrl = container.appendingPathComponent(manifestFileName)
    guard let data = try? Data(contentsOf: manifestUrl) else {
      throw StoreError.noVaults
    }
    return data
  }

  // MARK: - new passkeys

  /// Names shared with AutofillMirror in the app.
  private static let newPasskeysFolder = "new_passkeys"
  private static let newPasskeyAccountPrefix = "AutofillNewPasskey_"

  /// A random key for one new passkey.
  static func newSecret() throws -> Data {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw StoreError.notStored
    }
    return Data(bytes)
  }

  /// Keeps a new passkey until the app adds it to the vault. Each one has its
  /// own file, which nobody changes, so the app and the extension can never
  /// overwrite each other. Throws unless both the key and the file are stored.
  static func storeNewPasskey(_ sealed: Data, secret: Data, fileUuid: String) throws {
    let id = UUID().uuidString.lowercased()
    let folder = newPasskeysUrl(in: try containerUrl(), fileUuid: fileUuid)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // The key first. A file without one would be lost.
    let query = try newPasskeyQuery(id)
    var item = query
    item[kSecValueData as String] = Data(secret.base64EncodedString().utf8)
    // No biometrics on the item itself: they would tie it to this device and
    // to the enrolled faces, and the app reads it while the vault is open.
    // This extension only gets here after Face ID.
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else {
      logger.error("storing a key failed: \(status, privacy: .public)")
      throw StoreError.notStored
    }
    do {
      try sealed.write(
        to: folder.appendingPathComponent("\(id).kdbx"),
        options: [.atomic, .completeFileProtection])
    } catch {
      SecItemDelete(query as CFDictionary)
      throw StoreError.notStored
    }
  }

  private static func newPasskeys(in container: URL, fileUuid: String) -> [NewPasskeyFile] {
    let folder = newPasskeysUrl(in: container, fileUuid: fileUuid)
    let files =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
      ?? []
    return files.filter { $0.pathExtension == "kdbx" }.compactMap { file in
      guard var query = try? newPasskeyQuery(file.deletingPathExtension().lastPathComponent)
      else { return nil }
      query[kSecReturnData as String] = true
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
        let text = item as? Data, let secret = Data(base64Encoded: text)
      else {
        logger.error("no key for a new passkey")
        return nil
      }
      return NewPasskeyFile(path: file.path, secret: secret)
    }
  }

  /// The same characters as `_sanitize` in the app.
  private static func newPasskeysUrl(in container: URL, fileUuid: String) -> URL {
    let name = fileUuid.replacingOccurrences(
      of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
    return container.appendingPathComponent(newPasskeysFolder).appendingPathComponent(name)
  }

  private static func newPasskeyQuery(_ id: String) throws -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccessGroup as String: try appGroup(),
      kSecAttrAccount as String: newPasskeyAccountPrefix + id,
    ]
  }

  // MARK: - the shared keychain item

  private struct CachedKey: Decodable {
    let transformedKey: String
    let kdfFingerprint: String
  }

  /// Authenticate once before querying the cached keys.
  ///
  /// **The authentication is done here, explicitly, before the query.** A bulk
  /// `kSecMatchLimitAll` read does not put up authentication UI of its own —
  /// interactive evaluation is a single-item affair, and items whose access
  /// control would need interaction are dropped from the results instead. So
  /// handing this query an unevaluated `LAContext` does not produce one prompt
  /// covering N items; it produces no prompt and no items, which reads exactly
  /// like "nothing has been cached yet" and would send a device debugging
  /// session after the wrong layer entirely.
  ///
  /// With the context already evaluated, no item *requires* interaction any
  /// more, and the bulk read returns all of them without further UI. One sheet
  /// by construction rather than by hope.
  ///
  /// The policy has to match the access control the app wrote with, and that is
  /// `.biometryCurrentSet` — `biometric_storage` defaults `darwinBiometricOnly`
  /// to true. Two consequences worth knowing rather than discovering: a
  /// passcode cannot open these items, so `.deviceOwnerAuthentication` would
  /// authenticate and still return nothing; and the keys are invalidated by
  /// re-enrolling Face ID, which is intended — the next save re-caches them.
  ///
  /// iOS refuses to ask while it is still opening this screen, even if the view
  /// has appeared already. So this tries again for a moment, unless the task
  /// was cancelled.
  private static func authenticate(reason: String) async throws -> LAContext {
    let giveUp = ContinuousClock.now + .seconds(3)
    while true {
      do {
        return try await askOnce(reason: reason)
      } catch LAError.notInteractive {
        guard ContinuousClock.now < giveUp else {
          throw StoreError.cancelled
        }
        try await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  private static func askOnce(reason: String) async throws -> LAContext {
    let context = LAContext()
    // Hides the button for the passcode, which cannot open the cached keys.
    context.localizedFallbackTitle = ""
    do {
      try await context.evaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics,
        localizedReason: reason)
    } catch let error as LAError {
      switch error.code {
      case .userCancel, .userFallback, .appCancel, .systemCancel:
        throw StoreError.cancelled
      case .authenticationFailed:
        throw StoreError.notRecognized(biometryName(context))
      case .biometryLockout:
        throw StoreError.biometryLockout(biometryName(context))
      case .biometryNotEnrolled, .biometryNotAvailable:
        throw StoreError.biometryNotEnrolled
      default:
        throw error
      }
    }

    return context
  }

  private static func cachedKeys(_ context: LAContext) throws -> [String: CachedKey] {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccessGroup as String: try appGroup(),
      kSecReturnData as String: true,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
      kSecUseAuthenticationContext as String: context,
    ]

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let entries = item as? [[String: Any]] else {
      if status != errSecItemNotFound {
        logger.error("keychain read failed: \(status, privacy: .public)")
      }
      return [:]
    }

    var keys: [String: CachedKey] = [:]
    for entry in entries {
      guard let account = entry[kSecAttrAccount as String] as? String,
        account.hasPrefix(keychainAccountPrefix),
        let data = entry[kSecValueData as String] as? Data
      else {
        // Other items live under the same service — biometric_storage is also
        // what quick-unlock uses — so anything without our prefix is not ours.
        continue
      }
      let keyId = String(account.dropFirst(keychainAccountPrefix.count))
      do {
        keys[keyId] = try JSONDecoder().decode(CachedKey.self, from: data)
      } catch {
        logger.error(
          "cached key for \(keyId, privacy: .public) is not readable: \(error, privacy: .public)"
        )
      }
    }
    return keys
  }

  /// What this device calls its biometry, for a message that says it out loud.
  ///
  /// `biometryType` is only populated once `canEvaluatePolicy` has been called
  /// on the context, so it is called here rather than trusted to have run —
  /// the lockout path arrives from a *failed* evaluation, and reading the
  /// property off an untouched context returns `.none` and would name nothing.
  private static func biometryName(_ context: LAContext) -> String {
    _ = context.canEvaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics, error: nil)
    switch context.biometryType {
    case .faceID: return "Face ID"
    case .touchID: return "Touch ID"
    case .opticID: return "Optic ID"
    default: return "Biometric authentication"
    }
  }

  /// Whether there is a cached key, without reading it and without Face ID.
  ///
  /// Asks for one item at a time. A search for all of them leaves out those
  /// which need Face ID, so it would never find any. For a single one, iOS
  /// answers that it may not ask the user, which also means the item exists.
  private static func hasKey(_ keyId: String) throws -> Bool {
    let context = LAContext()
    context.interactionNotAllowed = true
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccessGroup as String: try appGroup(),
      kSecAttrAccount as String: keychainAccountPrefix + keyId,
      kSecMatchLimit as String: kSecMatchLimitOne,
      kSecUseAuthenticationContext as String: context,
    ]
    let status = SecItemCopyMatching(query as CFDictionary, nil)
    switch status {
    case errSecSuccess, errSecInteractionNotAllowed:
      return true
    case errSecItemNotFound:
      return false
    default:
      logger.error("keychain check failed: \(status, privacy: .public)")
      return false
    }
  }

  // MARK: - the manifest, as the app writes it

  private struct Manifest: Decodable {
    let entries: [Entry]

    struct Entry: Decodable {
      let fileUuid: String
      let name: String
      let fileName: String
      let kdfFingerprint: String
      let revision: String?
      /// Missing in a manifest of an older version.
      let canTakePasskeys: Bool?

      var keyId: String { revision ?? fileUuid }
    }
  }
}
