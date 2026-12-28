import Foundation

/// Tests which links the Mac app passes on to Dart, and when.
@main
struct WaitingLinksTests {
  static func main() {
    let signIn = URL(string: "authpass://links/app/oauth/code?code=sample")!
    let other = URL(string: "AuthPass://links/other")!
    let chrome = URL(string: "authpass://open/autofill")!
    let google = URL(string: "com.googleusercontent.apps.sample:/oauth?code=sample")!
    let file = URL(fileURLWithPath: "/tmp/sample.kdbx")

    let links = WaitingLinks()
    var delivered: [URL] = []

    // Links which start the app wait for Dart, in their order.
    precondition(links.open([signIn]))
    precondition(links.open([other]))
    links.start { delivered.append($0) }
    precondition(delivered == [signIn, other])

    // Later ones go there at once, and the old ones don't come back.
    delivered = []
    precondition(links.open([signIn]))
    precondition(delivered == [signIn])

    // Everything else is left to others.
    delivered = []
    for url in [chrome, google, file] {
      precondition(!links.open([url]))
    }
    precondition(delivered.isEmpty)
    precondition(!links.open([chrome, signIn]))
    precondition(delivered == [signIn])

    // Dart asks again after a hot restart.
    delivered = []
    links.start { delivered.append($0) }
    precondition(delivered.isEmpty)
    precondition(links.open([other]))
    precondition(delivered == [other])

    print("Links: passed")
  }
}
