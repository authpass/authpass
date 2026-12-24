import AppKit
import AuthenticationServices
import LocalAuthentication
import SwiftUI

/// Lives as long as the process, so it shows whether macOS keeps the extension
/// between fills (question 8).
@MainActor
final class Session {
  static let shared = Session()
  static let unlockedFor: TimeInterval = 60

  private let engine = Engine()
  private var unlockedUntil = Date.distantPast
  private var openRevision: String?
  private var openMarker: String?
  private var expiry: Task<Void, Never>?
  private(set) var requests = 0

  func begin(_ kind: String) -> Trace {
    requests += 1
    let left = Int(unlockedUntil.timeIntervalSinceNow)
    return Trace(
      "request \(requests) \(kind)",
      "process age \(processAge()) ms, unlocked for \(max(0, left)) s more, \(footprint())")
  }

  /// Still unlocked, for the vault that is mirrored right now, and the host was
  /// not locked since. Anything unreadable counts as locked.
  var isUnlocked: Bool {
    guard unlockedUntil > Date(), let revision = openRevision, let marker = openMarker else {
      return false
    }
    guard let now = try? Store.lockMarker(), now == marker else {
      note("lock marker changed since Touch ID")
      return false
    }
    return (try? Store.manifest().entries.first?.revision) == revision
  }

  func unlock(_ trace: Trace) async throws -> Engine {
    if isUnlocked {
      trace.step("still unlocked, no Touch ID")
      return engine
    }
    guard let vault = try Store.manifest().entries.first else { throw StoreError.noVault }
    let path = try Store.container().appendingPathComponent(vault.fileName).path
    trace.step("manifest read, vault readable: \(FileManager.default.isReadableFile(atPath: path))")

    try engine.start(
      dart: Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/App.framework"))
    trace.step("engine.run returned")
    _ = try await engine.call("ping")
    trace.step("Dart answered")

    // Read before asking, so locking while the prompt is up counts as well.
    let marker = try Store.lockMarker()
    let context = LAContext()
    trace.step("asking for Touch ID")
    try await context.evaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics, localizedReason: "fill a password (prototype)")
    trace.step("Touch ID accepted")
    let key = try Store.key(vault, context: context)
    trace.step("cached key read")
    let count = try await engine.open(vault, path: path, key: key)
    trace.step("vault open, \(count)")

    openRevision = vault.revision
    openMarker = marker
    unlockedUntil = Date().addingTimeInterval(Self.unlockedFor)
    expiry?.cancel()
    expiry = Task {
      try? await Task.sleep(for: .seconds(Self.unlockedFor))
      guard !Task.isCancelled else { return }
      _ = try? await engine.call("close")
      openRevision = nil
      note("unlocked time ended, vault dropped, process age \(processAge()) ms, \(footprint())")
    }
    return engine
  }
}

@MainActor
struct Trace {
  let name: String
  let start = Date()

  init(_ name: String, _ detail: String) {
    self.name = name
    note("\(name): \(detail)")
  }

  func step(_ what: String) {
    let elapsed = Int(Date().timeIntervalSince(start) * 1000)
    note("\(name) +\(elapsed) ms: \(what), \(footprint())")
  }
}

@MainActor
final class Model: ObservableObject {
  @Published var status = "Starting…"
  @Published var matches: [Match] = []
  var pick: (Match) -> Void = { _ in }
  var openHost: () -> Void = {}
  var cancel: () -> Void = {}
}

struct Picker: View {
  @ObservedObject var model: Model

  var body: some View {
    VStack(alignment: .leading) {
      Text("AuthPass AutoFill prototype").font(.headline)
      Text(model.status).foregroundStyle(.secondary)
      List(model.matches) { match in
        Button("\(match.label) (\(match.username))") { model.pick(match) }
      }
      HStack {
        Button("Open host app") { model.openHost() }
        Spacer()
        Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
      }
    }
    .padding()
    .frame(width: 420, height: 320)
  }
}

@objc(CredentialProviderViewController)
final class CredentialProviderViewController: ASCredentialProviderViewController {
  private let model = Model()

  override func loadView() {
    view = NSHostingView(rootView: Picker(model: model))
    preferredContentSize = NSSize(width: 420, height: 320)
    model.cancel = { [weak self] in self?.fail(.userCanceled) }
    model.openHost = { [weak self] in self?.openHost() }
  }

  override func viewDidDisappear() {
    super.viewDidDisappear()
    note("sheet disappeared")
  }

  // The user opened the full list.
  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    let trace = Session.shared.begin("list")
    note("asked for \(serviceIdentifiers.map { "\($0.type.rawValue):\($0.identifier)" })")
    model.pick = { [weak self] match in
      self?.run(trace) { engine in
        try await self?.fill(engine, match.fileUuid, match.uuid, trace)
      }
    }
    run(trace) { [model] engine in
      model.matches = try await engine.match(serviceIdentifiers.map(\.identifier))
      model.status = "\(model.matches.count) matches"
      trace.step("list shown, \(model.matches.count) matches")
    }
  }

  // The user chose a suggestion. No UI is allowed here.
  override func provideCredentialWithoutUserInteraction(for request: any ASCredentialRequest) {
    let trace = Session.shared.begin("no-UI \(request.type.rawValue)")
    guard request.type == .password, Session.shared.isUnlocked else {
      trace.step("needs the sheet")
      fail(.userInteractionRequired)
      return
    }
    fill(request, trace)
  }

  override func prepareInterfaceToProvideCredential(for request: any ASCredentialRequest) {
    let trace = Session.shared.begin("sheet \(request.type.rawValue)")
    guard request.type == .password else {
      fail(.failed)
      return
    }
    fill(request, trace)
  }

  private func fill(_ request: any ASCredentialRequest, _ trace: Trace) {
    let parts = (request.credentialIdentity.recordIdentifier ?? "").split(separator: "|")
    guard parts.count == 2 else {
      fail(.credentialIdentityNotFound)
      return
    }
    run(trace) { [weak self] engine in
      try await self?.fill(engine, String(parts[0]), String(parts[1]), trace)
    }
  }

  private func fill(_ engine: Engine, _ file: String, _ entry: String, _ trace: Trace) async throws {
    let (user, password) = try await engine.credential(file: file, entry: entry)
    trace.step("credential handed to macOS")
    extensionContext.completeRequest(
      withSelectedCredential: ASPasswordCredential(user: user, password: password))
  }

  private func run(_ trace: Trace, _ work: @escaping @MainActor (Engine) async throws -> Void) {
    Task { @MainActor in
      do {
        try await work(try await Session.shared.unlock(trace))
      } catch {
        trace.step("FAILED \(error)")
        model.status = "Failed: \(error)"
        if error is LAError { fail(.userCanceled) }
      }
    }
  }

  private func fail(_ code: ASExtensionError.Code) {
    extensionContext.cancelRequest(withError: ASExtensionError(code))
  }

  // Question 6.
  private func openHost() {
    // …/Host.app/Contents/PlugIns/Autofill.appex
    let host = Bundle.main.bundleURL
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    note("opening \(host.lastPathComponent)")
    NSWorkspace.shared.openApplication(at: host, configuration: .init()) { app, error in
      let pid = app?.processIdentifier ?? -1
      let problem = error.map { "\($0)" } ?? "none"
      note("host opened: pid \(pid), error \(problem)")
    }
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(3))
      note("3 s later, sheet visible: \(self?.view.window?.isVisible ?? false)")
    }
  }
}
