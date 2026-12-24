import AppKit
import AuthenticationServices
import LocalAuthentication
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
  // Like AuthPass: closing the window quits.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct HostApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
  @StateObject private var host = Host()

  var body: some Scene {
    WindowGroup("AuthPass AutoFill prototype") {
      VStack(alignment: .leading, spacing: 12) {
        Text(host.status).textSelection(.enabled)
        HStack {
          Button("Install 2000 entries") { host.install(2000) }
          Button("Install 5000 entries") { host.install(5000) }
          Button("Publish suggestions") { host.publish() }
          Button("Lock") { host.lock() }
          Button("Remove everything") { host.remove() }
        }
      }
      .padding(24)
      .frame(minWidth: 620, minHeight: 160)
      .task { await host.launched() }
    }
  }
}

@MainActor
final class Host: ObservableObject {
  @Published var status = "Starting…"
  private var log: [String] = []
  private let selfTestEngine = Engine()

  /// `open Host.app --args --install 5000 --self-test`
  func launched() async {
    say("launched, process age \(processAge()) ms")
    let args = CommandLine.arguments
    if let index = args.firstIndex(of: "--install"), index + 1 < args.count,
      let count = Int(args[index + 1])
    {
      install(count)
    } else if (try? Store.manifest()) == nil {
      install(2000)
    } else {
      say("installed: \((try? Store.manifest().entries.first?.name) ?? "?")")
      publish()
    }
    if args.contains("--self-test") { await selfTest() }
  }

  private func say(_ line: String) {
    note(line)
    log = (log + [line]).suffix(12)
    status = log.joined(separator: "\n")
  }

  private func fixture(_ count: Int) throws -> (URL, CachedKey) {
    guard let vault = Bundle.main.url(forResource: "vault_\(count)", withExtension: "kdbx"),
      let key = Bundle.main.url(forResource: "vault_\(count)", withExtension: "json")
    else { throw StoreError.noVault }
    return (vault, try JSONDecoder().decode(CachedKey.self, from: Data(contentsOf: key)))
  }

  func install(_ count: Int) {
    do {
      let (vault, key) = try fixture(count)
      try Store.install(vault: vault, key: key, name: "Synthetic \(count)")
      say("installed vault with \(count) entries, key stored behind Touch ID")
      publish()
    } catch { say("install FAILED \(error)") }
  }

  func lock() {
    do {
      try Store.lock()
      say("locked: marker written")
    } catch { say("lock FAILED \(error)") }
  }

  func remove() {
    do {
      try Store.removeAll()
      ASCredentialIdentityStore.shared.removeAllCredentialIdentities()
      say("removed vault, key and suggestions")
    } catch { say("remove FAILED \(error)") }
  }

  func publish() {
    Task {
      let state = await ASCredentialIdentityStore.shared.state()
      guard state.isEnabled else {
        say("extension is not turned on in System Settings yet")
        return
      }
      struct Suggestion: Decodable {
        let uuid: String
        let username: String
      }
      struct Fixture: Decodable { let suggestions: [Suggestion] }
      do {
        guard let name = try Store.manifest().entries.first?.name,
          let count = name.split(separator: " ").last,
          let url = Bundle.main.url(forResource: "vault_\(count)", withExtension: "json")
        else { throw StoreError.noVault }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let identities: [any ASCredentialIdentity] = fixture.suggestions.map {
          ASPasswordCredentialIdentity(
            serviceIdentifier: .init(identifier: "localhost", type: .domain),
            user: $0.username, recordIdentifier: "synthetic|\($0.uuid)")
        }
        try await ASCredentialIdentityStore.shared.replaceCredentialIdentities(identities)
        say("extension is on, published \(identities.count) suggestions for localhost")
      } catch { say("publish FAILED \(error)") }
    }
  }

  /// Same engine, sandbox and hardened runtime as the extension, but in the
  /// app. Narrows down a failure before anything is turned on in Settings.
  private func selfTest() async {
    let start = Date()
    func step(_ what: String) {
      say("self-test +\(Int(Date().timeIntervalSince(start) * 1000)) ms: \(what), \(footprint())")
    }
    do {
      let dart = Bundle.main.bundleURL.appendingPathComponent(
        "Contents/PlugIns/Autofill.appex/Contents/Frameworks/App.framework")
      try selfTestEngine.start(dart: dart)
      _ = try await selfTestEngine.call("ping")
      step("Dart answered")
      let vault = try Store.manifest().entries[0]
      let count = Int(vault.name.split(separator: " ").last ?? "") ?? 2000
      let path = try Store.container().appendingPathComponent(vault.fileName).path
      let opened = try await selfTestEngine.open(vault, path: path, key: try fixture(count).1)
      step("vault open, \(opened)")
      let first = try await selfTestEngine.match(["http://localhost:8765"])
      step("matches: \(first.map(\.username))")
      _ = try await selfTestEngine.match(["http://localhost:8765"])
      step("second match")
      let context = LAContext()
      context.interactionNotAllowed = true
      do {
        _ = try Store.key(vault, context: context)
        step("UNEXPECTED: key readable without Touch ID")
      } catch { step("key without Touch ID refused: \(error)") }
    } catch { step("FAILED \(error)") }
  }
}
