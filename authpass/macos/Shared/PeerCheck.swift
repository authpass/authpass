import Foundation
import LightweightCodeRequirements
import Security

/// Which program is at the other end of a socket.
///
/// The app and its AutoFill extension accept nobody but each other: a stranger
/// could otherwise create passkeys without Touch ID, or hand a website a key of
/// its own. Every program of the user can reach the socket's folder.
@available(macOS 15.0, *)
struct Peer {
  let identifier: String
  /// Where it has to be, next to or around the running program.
  let location: URL

  private static let team = "64ZPC769JY"

  /// Asks the kernel who opened the other end. The process cannot influence the
  /// answer, and the audit token stays unique when a process id is used again.
  func isConnected(to socket: Int32) -> Bool {
    var token = audit_token_t()
    var size = socklen_t(MemoryLayout<audit_token_t>.size)
    guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0,
      size == socklen_t(MemoryLayout<audit_token_t>.size)
    else { return false }
    // Look at the running code. The sandbox may hide the file it came from.
    let attributes: [CFString: Any] = [
      kSecGuestAttributeAudit: withUnsafeBytes(of: &token) { Data($0) },
      kSecGuestAttributeDynamicCode: true,
    ]
    var guest: SecCode?
    guard
      SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &guest) == errSecSuccess,
      let guest, let requirement = try? Self.requirement(identifier)
    else { return false }
    let result = SecCodeCheckValidityWithProcessRequirement(
      code: guest, flags: [], requirement: requirement)
    guard result.signatureIsValid, result.requirementMatched else { return false }
    return Self.path(of: guest) == location.standardizedFileURL.path
  }

  /// Apple signs downloads from the App Store and TestFlight itself, so ask for
  /// the team and the channel instead of a certificate.
  private static func requirement(_ identifier: String) throws -> ProcessCodeRequirement {
    #if DEBUG
      return try ProcessCodeRequirement.allOf {
        TeamIdentifier(team)
        SigningIdentifier(identifier)
        ValidationCategory(.development)
      }
    #else
      return try ProcessCodeRequirement.allOf {
        TeamIdentifier(team)
        SigningIdentifier(identifier)
        ValidationCategory.in(.developerID, .testflight, .appStore)
      }
    #endif
  }

  private static func path(of guest: SecCode) -> String? {
    var code: SecStaticCode?
    var url: CFURL?
    guard SecCodeCopyStaticCode(guest, [], &code) == errSecSuccess, let code,
      SecCodeCopyPath(code, [], &url) == errSecSuccess
    else { return nil }
    return (url as URL?)?.standardizedFileURL.path
  }
}
