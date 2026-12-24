import Foundation
import LightweightCodeRequirements
import Security

/// Which program is at the other end of a socket.
///
/// This turns strangers away early, but it proves nothing. A program can connect,
/// write and then replace itself with the real one before we look, and somebody
/// else may still hold the same connection. What proves who is there is the key
/// of `SecureConversation`.
@available(macOS 15.0, *)
struct Peer {
  let identifier: String
  /// Where it has to be, next to or around the running program.
  let location: URL

  private static let team = "64ZPC769JY"

  /// Looks at the program which used the other end last.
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
