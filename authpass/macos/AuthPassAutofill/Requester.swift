import AuthenticationServices

/// Who asks for a password, as far as macOS says.
struct Requester: Equatable {
  /// Addresses of websites. Only these can match an entry.
  let sites: [String]
  /// To show to the user. Nil if macOS named nobody.
  let name: String?

  /// Newer versions of macOS can also name an app by its id. An id such as
  /// `TEAM.com.example.github.com` says nothing about the website, so it must
  /// never match one.
  init(_ identifiers: [ASCredentialServiceIdentifier]) {
    sites = identifiers.compactMap { service in
      switch service.type {
      case .domain:
        return Self.address(ofHost: service.identifier)
      case .URL:
        let scheme = URL(string: service.identifier)?.scheme?.lowercased()
        // Swift and Dart find different hosts in an address with a backslash.
        return (scheme == "https" || scheme == "http") && !service.identifier.contains("\\")
          ? service.identifier : nil
      default:
        return nil
      }
    }
    name = sites.first.map { URL(string: $0)?.host() ?? $0 } ?? identifiers.first?.identifier
  }

  /// Dart takes a bare name without a dot, such as `localhost`, for an app.
  private static func address(ofHost host: String) -> String {
    let isIPv6 = host.filter { $0 == ":" }.count > 1 && !host.hasPrefix("[")
    return isIPv6 ? "https://[\(host)]" : "https://\(host)"
  }
}
