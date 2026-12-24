import Foundation

/// Asks the AuthPass app over a socket in the app group folder. The other end is
/// PasskeyListener.swift. One connection for each question.
@available(macOS 15.0, *)
@MainActor
final class AppConnection: PasskeySaver {
  private let path: String
  private let app: Peer

  init(folder: URL, app: URL) throws {
    guard let identifier = Self.appIdentifier else { throw AutofillProblem.failed }
    path = folder.appendingPathComponent(LocalSocket.name).path
    self.app = Peer(identifier: identifier, location: app)
  }

  /// The extension's own id is the app's with one more part.
  private static var appIdentifier: String? {
    Bundle.main.bundleIdentifier.flatMap { id in
      id.lastIndex(of: ".").map { String(id[..<$0]) }
    }
  }

  func vaults() async throws -> OpenVaults {
    let answer: [String: Any]
    do {
      // The app may be busy opening a database. It is asked again.
      answer = try await ask("vaults", [:], timeout: 5)
    } catch LocalSocket.Failure.notConnected, LocalSocket.Failure.broken {
      return .none
    }
    guard let isOpen = answer["isOpen"] as? Bool, let rows = answer["vaults"] as? [[String: Any]]
    else { throw AutofillProblem.failed }
    return OpenVaults(
      isOpen: isOpen,
      vaults: rows.compactMap { row in
        guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
        return OpenVault(id: id, name: name)
      })
  }

  func create(_ passkey: NewPasskey, in vault: OpenVault) async throws -> NewPasskeyAnswer {
    let answer: [String: Any]
    do {
      // Saving may upload the database. The window can be closed meanwhile.
      answer = try await ask(
        "create",
        [
          "site": passkey.site, "vault": vault.id, "userHandle": passkey.userHandle,
          "username": passkey.account, "algorithms": passkey.algorithms,
          "excluded": passkey.excluded,
        ], timeout: 0)
    } catch LocalSocket.Failure.notConnected, LocalSocket.Failure.broken {
      return .failed
    }
    switch answer["error"] as? String {
    case "registered": return .registered
    case "exists": return .exists
    case .some: return .failed
    case nil: break
    }
    guard let credentialID = answer["credentialId"] as? Data, !credentialID.isEmpty,
      let attestationObject = answer["attestationObject"] as? Data, !attestationObject.isEmpty
    else { return .failed }
    return .created(
      CreatedPasskey(credentialID: credentialID, attestationObject: attestationObject))
  }

  private func ask(
    _ method: String, _ arguments: [String: Any], timeout: Int
  ) async throws -> [String: Any] {
    let (path, app) = (path, app)
    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(
          with: Result {
            let socket = try LocalSocket.connect(to: path)
            defer { socket.close() }
            // Before anything is sent, and nothing it says counts otherwise.
            guard app.isConnected(to: socket.descriptor) else { throw AutofillProblem.failed }
            socket.setTimeout(timeout)
            try socket.send(["method": method, "arguments": arguments])
            return try socket.receive()
          })
      }
    }
  }
}

/// Before macOS 15 the two cannot check each other.
@MainActor
final class NoAppConnection: PasskeySaver {
  func vaults() async throws -> OpenVaults { throw AutofillProblem.cannotCreatePasskeys }
  func create(_ passkey: NewPasskey, in vault: OpenVault) async throws -> NewPasskeyAnswer {
    throw AutofillProblem.cannotCreatePasskeys
  }
}
