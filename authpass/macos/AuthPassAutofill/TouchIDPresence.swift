import Foundation
import LocalAuthentication
import os

/// One Touch ID prompt, which releases the keys the app cached.
///
/// The keys are bound to the enrolled fingerprints (`biometryCurrentSet` in
/// biometric_storage). A password, a passcode or a watch cannot release them.
@MainActor
final class TouchIDPresence: PresenceCheck {
  /// Service and account names of biometric_storage and AutofillMirror.
  private nonisolated static let service = "flutter_biometric_storage"
  private nonisolated static let accountPrefix = "AutofillTransformedKeys_"
  private nonisolated static let logger = Logger(
    subsystem: "design.codeux.authpass", category: "autofill")

  private let accessGroup: String
  private let context = LAContext()

  init(accessGroup: String) {
    self.accessGroup = accessGroup
    // No "Use Password…": a password could not release the keys.
    context.localizedFallbackTitle = ""
  }

  func obstacle() -> AutofillProblem? {
    var error: NSError?
    guard !context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    else { return nil }
    return error.map { Self.problem(for: $0) } ?? .failed
  }

  func verify(_ reason: TouchIDReason) async throws {
    let text =
      switch reason {
      case .fillPassword: autofillText("TouchIdReason")
      case .fillCode: autofillText("TouchIdCodeReason")
      case .signIn: autofillText("TouchIdSignInReason")
      case .createPasskey: autofillText("TouchIdCreateReason")
      }
    do {
      try await context.evaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics, localizedReason: text)
    } catch {
      throw Self.problem(for: error)
    }
  }

  func invalidate() {
    context.invalidate()
  }

  nonisolated static func problem(for error: any Error) -> AutofillProblem {
    guard let error = error as? LAError else { return .failed }
    switch error.code {
    case .userCancel, .appCancel, .systemCancel, .userFallback, .invalidContext:
      return .cancelled
    case .authenticationFailed:
      return .touchIDNotRecognized
    case .biometryLockout:
      return .touchIDLockedOut
    case .biometryNotEnrolled, .passcodeNotSet:
      return .touchIDNotSetUp
    case .biometryNotAvailable:
      return .touchIDMissing
    case .biometryNotPaired, .biometryDisconnected:
      return .touchIDDisconnected
    default:
      return .failed
    }
  }

  /// The search does not ask for Touch ID itself. It leaves out whatever the
  /// prompt before did not release.
  func keys(for vaults: [SharedVault]) async throws -> [String: CachedKey] {
    let wanted = Set(vaults.map(\.keyId))
    let context = context
    let accessGroup = accessGroup
    // The keychain can take a while, and the sheet has to stay usable.
    return try await Task.detached {
      try Self.read(wanted, accessGroup: accessGroup, context: context)
    }.value
  }

  private nonisolated static func read(
    _ wanted: Set<String>, accessGroup: String, context: LAContext
  ) throws -> [String: CachedKey] {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccessGroup as String: accessGroup,
      kSecUseDataProtectionKeychain as String: true,
      kSecReturnData as String: true,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
      kSecUseAuthenticationContext as String: context,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    // Right after a successful Touch ID, a refusal means that the fingerprints
    // are not those the keys were stored for.
    if status == errSecItemNotFound || status == errSecAuthFailed {
      return [:]
    }
    guard status == errSecSuccess, let items = result as? [[String: Any]] else {
      logger.error("keychain read failed: \(status, privacy: .public)")
      throw AutofillProblem.failed
    }
    var keys: [String: CachedKey] = [:]
    for item in items {
      guard let account = item[kSecAttrAccount as String] as? String,
        account.hasPrefix(accountPrefix),
        let data = item[kSecValueData as String] as? Data
      else { continue }
      let keyId = String(account.dropFirst(accountPrefix.count))
      guard wanted.contains(keyId),
        let stored = try? JSONDecoder().decode(StoredKey.self, from: data),
        let transformedKey = Data(base64Encoded: stored.transformedKey)
      else { continue }
      keys[keyId] = CachedKey(
        transformedKey: transformedKey, kdfFingerprint: stored.kdfFingerprint)
    }
    return keys
  }

  private struct StoredKey: Decodable {
    let transformedKey: String
    let kdfFingerprint: String
  }
}
