import FlutterMacOS
import Foundation

enum EngineError: Error {
  case noDartBundle(String)
  case startFailed
  case dart(String)
}

/// `autofill_module`, headless. The Dart framework is passed explicitly because
/// Flutter's own lookup does not work in an extension (flutter#124755).
@MainActor
final class Engine {
  private var engine: FlutterEngine?
  private var channel: FlutterMethodChannel?

  func start(dart: URL) throws {
    guard engine == nil else { return }
    guard let bundle = Bundle(url: dart) else {
      throw EngineError.noDartBundle(dart.path)
    }
    let engine = FlutterEngine(
      name: "autofill",
      project: FlutterDartProject(precompiledDartBundle: bundle),
      allowHeadlessExecution: true)
    guard engine.run(withEntrypoint: nil) else { throw EngineError.startFailed }
    self.engine = engine
    channel = FlutterMethodChannel(
      name: "design.codeux.authpass/autofill", binaryMessenger: engine.binaryMessenger)
  }

  func call(_ method: String, _ arguments: Any? = nil) async throws -> Any? {
    guard let channel else { throw EngineError.startFailed }
    return try await withCheckedThrowingContinuation { continuation in
      channel.invokeMethod(method, arguments: arguments) { result in
        if let error = result as? FlutterError {
          continuation.resume(throwing: EngineError.dart(error.code))
        } else {
          continuation.resume(returning: result)
        }
      }
    }
  }

  func open(_ vault: Vault, path: String, key: CachedKey) async throws -> String {
    let result = try await call(
      "openVaults",
      [
        "vaults": [
          [
            "fileUuid": vault.fileUuid,
            "name": vault.name,
            "path": path,
            "transformedKey": FlutterStandardTypedData(
              bytes: Data(base64Encoded: key.transformedKey)!),
            "kdfFingerprint": key.kdfFingerprint,
          ]
        ]
      ])
    let row = (result as? [[String: Any]])?.first ?? [:]
    let status = "\(row["status"] ?? "?")"
    guard status == "open" else { throw EngineError.dart(status) }
    return "\(row["entryCount"] ?? "?") entries"
  }

  func match(_ identifiers: [String]) async throws -> [Match] {
    let rows =
      try await call("matchEntries", ["identifiers": identifiers, "limit": 50])
      as? [[String: Any]] ?? []
    return rows.map {
      Match(
        fileUuid: $0["fileUuid"] as? String ?? "", uuid: $0["uuid"] as? String ?? "",
        label: $0["label"] as? String ?? "", username: $0["username"] as? String ?? "")
    }
  }

  func credential(file: String, entry: String) async throws -> (String, String) {
    let row =
      try await call("credentialFor", ["fileUuid": file, "uuid": entry]) as? [String: Any] ?? [:]
    return (row["username"] as? String ?? "", row["password"] as? String ?? "")
  }
}

struct Match: Identifiable {
  let fileUuid: String
  let uuid: String
  let label: String
  let username: String
  var id: String { "\(fileUuid)|\(uuid)" }
}
