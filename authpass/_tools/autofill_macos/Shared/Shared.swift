import Darwin
import Foundation
import LocalAuthentication
import Security
import os

/// Development ids only. The live ids and group must never appear here.
enum Ids {
  static let group = "group.design.codeux.authpass.debug"
  static let host = "design.codeux.authpass.debug"
}

/// Everything the questions are answered from. Read it with
/// `log show --predicate 'subsystem == "design.codeux.authpass.debug"'`.
/// Never pass a password or key to it.
func note(_ message: String) {
  Logger(subsystem: Ids.host, category: "prototype")
    .notice("[\(ProcessInfo.processInfo.processName, privacy: .public) \(getpid())] \(message, privacy: .public)")
}

func footprint() -> String {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
  let status = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  guard status == KERN_SUCCESS else { return "? MB" }
  return "\(info.phys_footprint / 1_048_576) MB"
}

/// Milliseconds since the kernel started this process.
func processAge() -> Int {
  var info = kinfo_proc()
  var size = MemoryLayout<kinfo_proc>.stride
  var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
  guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
  let start = info.kp_proc.p_starttime
  let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
  return Int((Date().timeIntervalSince1970 - started) * 1000)
}

struct Vault: Codable {
  let fileUuid: String
  let name: String
  let fileName: String
  let kdfFingerprint: String
  let revision: String
}

struct Manifest: Codable {
  var version = 1
  let entries: [Vault]
}

struct CachedKey: Codable {
  let transformedKey: String
  let kdfFingerprint: String
}

enum StoreError: Error {
  case noContainer
  case noVault
  case keychain(OSStatus)
}

/// Same layout as the iOS mirror: vault and manifest in the group container,
/// key in the group's keychain access group behind `.biometryCurrentSet`.
enum Store {
  private static let service = "autofill_prototype"
  private static let account = "AutofillTransformedKeys_"

  static func container() throws -> URL {
    guard
      let url = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Ids.group)
    else { throw StoreError.noContainer }
    return url
  }

  static func manifest() throws -> Manifest {
    let url = try container().appendingPathComponent("autofill_manifest.json")
    guard let data = try? Data(contentsOf: url) else { throw StoreError.noVault }
    return try JSONDecoder().decode(Manifest.self, from: data)
  }

  private static func query(_ revision: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account + revision,
      kSecAttrAccessGroup as String: Ids.group,
      kSecUseDataProtectionKeychain as String: true,
    ]
  }

  static func key(_ vault: Vault, context: LAContext) throws -> CachedKey {
    var request = query(vault.revision)
    request[kSecReturnData as String] = true
    request[kSecUseAuthenticationContext as String] = context
    var item: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else {
      throw StoreError.keychain(status)
    }
    return try JSONDecoder().decode(CachedKey.self, from: data)
  }

  /// Changes every time the user locks the host (question 10). Empty until the
  /// first lock.
  static func lockMarker() throws -> String {
    let url = try container().appendingPathComponent("autofill_lock")
    guard FileManager.default.fileExists(atPath: url.path) else { return "" }
    return try String(contentsOf: url, encoding: .utf8)
  }

  // MARK: - host only

  static func lock() throws {
    try UUID().uuidString.write(
      to: container().appendingPathComponent("autofill_lock"), atomically: true, encoding: .utf8)
  }

  static func install(vault source: URL, key: CachedKey, name: String) throws {
    try removeAll()
    let vault = Vault(
      fileUuid: "synthetic", name: name, fileName: "vault.kdbx",
      kdfFingerprint: key.kdfFingerprint, revision: UUID().uuidString)
    var error: Unmanaged<CFError>?
    guard
      let access = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, &error)
    else { throw error!.takeRetainedValue() as Error }
    var item = query(vault.revision)
    item[kSecAttrAccessControl as String] = access
    item[kSecValueData as String] = try JSONEncoder().encode(key)
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { throw StoreError.keychain(status) }

    let folder = try container()
    try Data(contentsOf: source)
      .write(to: folder.appendingPathComponent(vault.fileName), options: .atomic)
    try JSONEncoder().encode(Manifest(entries: [vault]))
      .write(to: folder.appendingPathComponent("autofill_manifest.json"), options: .atomic)
  }

  static func removeAll() throws {
    let folder = try container()
    for vault in (try? manifest().entries) ?? [] {
      SecItemDelete(query(vault.revision) as CFDictionary)
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(vault.fileName))
    }
    try? FileManager.default.removeItem(
      at: folder.appendingPathComponent("autofill_manifest.json"))
  }
}
