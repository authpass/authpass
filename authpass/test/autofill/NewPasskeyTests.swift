import Foundation

// Creating passkeys in the macOS AutoFill extension, without the app or Touch
// ID. Part of AutofillUnlockTests.swift.

private let request = NewPasskey(
  site: "example.com", account: "ann", userHandle: Data([2]), clientDataHash: Data([5]),
  algorithms: [-257, -7], excluded: [Data([9])])
private let created = CreatedPasskey(credentialID: Data([1]), attestationObject: Data([3]))
private let one = OpenVault(id: "one", name: "One")
private let two = OpenVault(id: "two", name: "Two")

@MainActor
private final class FakeApp: PasskeySaver {
  /// What the app has open, one after the other. The last one stays.
  var open: [OpenVaults]
  var answer = NewPasskeyAnswer.created(created)
  var error: AutofillProblem?
  var asked = 0
  var saved: [(passkey: NewPasskey, vault: OpenVault)] = []
  var beforeAnswer: () -> Void = {}

  init(_ open: OpenVaults...) { self.open = open }

  func vaults() async throws -> OpenVaults {
    asked += 1
    if let error { throw error }
    return open.count > 1 ? open.removeFirst() : open[0]
  }
  func create(_ passkey: NewPasskey, in vault: OpenVault) async throws -> NewPasskeyAnswer {
    saved.append((passkey, vault))
    beforeAnswer()
    return answer
  }
}

@MainActor
private final class Window {
  let world = World()
  let app: FakeApp
  var results: [String] = []
  var pauses = 0
  var onPause: () -> Void = {}
  private(set) var model: NewPasskeyModel!

  init(_ app: FakeApp, _ passkey: NewPasskey = request) {
    self.app = app
    let world = world
    model = NewPasskeyModel(
      passkey: passkey, app: app,
      makePresence: {
        let presence = FakePresence(world: world)
        world.presences.append(presence)
        return presence
      },
      isScreenLocked: { world.screenLocked },
      pause: { [unowned self] in
        pauses += 1
        onPause()
        await Task.yield()
      },
      onCreate: { [unowned self] in results.append($0 == created ? "created" : "other") },
      onRegistered: { [unowned self] in results.append("registered") },
      onCancel: { [unowned self] in results.append("cancelled") })
  }

  /// Prompts, without the ones which only looked for an obstacle.
  var prompts: [FakePresence] { world.presences.filter(\.prompted) }
}

private let ready = OpenVaults(isOpen: true, vaults: [one])

@MainActor
let newPasskeyTests: [(String, @MainActor () async throws -> Void)] = [
  ("a new passkey asks for Touch ID and is saved by the app", {
    let window = Window(FakeApp(ready))
    await window.model.start()
    precondition(window.results == ["created"] && window.prompts.count == 1)
    precondition(window.prompts[0].reason == .createPasskey)
    precondition(window.app.saved.count == 1 && window.app.saved[0].passkey == request)
    precondition(window.app.saved[0].vault == one)
    precondition(window.model.isFinished && window.prompts[0].invalidated)
  }),
  ("with several databases the user chooses one first", {
    let window = Window(FakeApp(OpenVaults(isOpen: true, vaults: [one, two])))
    await window.model.start()
    precondition(window.model.content == .form && window.prompts.isEmpty)
    window.model.vault = two
    await window.model.create()
    precondition(window.app.saved[0].vault == two && window.results == ["created"])
  }),
  ("the window waits for AuthPass and then does not surprise with Touch ID", {
    let app = FakeApp(.none, .none, OpenVaults(isOpen: true, vaults: []), ready)
    let window = Window(app)
    var shown: [NewPasskeyModel.Content] = []
    window.onPause = { shown.append(window.model.content) }
    await window.model.start()
    precondition(shown == [.waiting(isOpen: false), .waiting(isOpen: false), .waiting(isOpen: true)])
    precondition(window.model.content == .form && window.prompts.isEmpty && app.saved.isEmpty)
    await window.model.create()
    precondition(window.results == ["created"])
  }),
  ("closing the window ends the wait", {
    let window = Window(FakeApp(.none))
    window.onPause = { if window.pauses == 3 { window.model.finish() } }
    await window.model.start()
    precondition(window.app.asked == 3 && window.results.isEmpty)
  }),
  ("nothing is saved without Touch ID", {
    for problem in [AutofillProblem.cancelled, .touchIDNotRecognized, .touchIDLockedOut] {
      let window = Window(FakeApp(ready))
      window.world.touchAtOnce = false
      let started = Task { await window.model.start() }
      await until { window.prompts.last?.isWaiting == true }
      window.prompts[0].finish(problem)
      await started.value
      precondition(window.app.saved.isEmpty && window.results.isEmpty)
      // Closing the prompt goes back to the button.
      precondition(window.model.content == (problem == .cancelled ? .form : .problem(problem)))
    }
    let locked = Window(FakeApp(ready))
    locked.world.screenLocked = true
    await locked.model.start()
    precondition(locked.app.saved.isEmpty && locked.model.content == .form)
  }),
  ("closing the window during Touch ID or while saving answers nothing", {
    let window = Window(FakeApp(ready))
    window.world.touchAtOnce = false
    let started = Task { await window.model.start() }
    await until { window.prompts.last?.isWaiting == true }
    window.model.cancel()
    await started.value
    precondition(window.prompts[0].invalidated && window.app.saved.isEmpty)
    precondition(window.results == ["cancelled"])

    let saving = Window(FakeApp(ready))
    saving.app.beforeAnswer = {
      precondition(saving.model.content == .saving)
      saving.model.finish()
    }
    await saving.model.start()
    precondition(saving.app.saved.count == 1 && saving.results.isEmpty)
    await saving.model.start()
    await saving.model.create()
    precondition(saving.app.saved.count == 1, "a closed window does nothing")
  }),
  ("every answer of the app has its message", {
    let known = Window(FakeApp(ready))
    known.app.answer = .registered
    await known.model.start()
    precondition(known.results == ["registered"])
    for (answer, problem) in [
      (NewPasskeyAnswer.exists, AutofillProblem.passkeyExists), (.failed, .passkeyNotSaved),
    ] {
      let window = Window(FakeApp(ready))
      window.app.answer = answer
      await window.model.start()
      precondition(window.model.content == .problem(problem) && window.results.isEmpty)
      // Trying again asks for Touch ID again.
      window.app.answer = .created(created)
      await window.model.start()
      precondition(window.results == ["created"] && window.prompts.count == 2)
    }
  }),
  ("what cannot work is said before Touch ID", {
    let algorithm = Window(
      FakeApp(ready),
      NewPasskey(
        site: "example.com", account: "ann", userHandle: Data([2]), clientDataHash: Data([5]),
        algorithms: [-257], excluded: []))
    await algorithm.model.start()
    precondition(algorithm.model.content == .problem(.passkeyNotAccepted))
    precondition(algorithm.app.asked == 0)

    let missing = Window(FakeApp(ready))
    missing.world.obstacle = .touchIDMissing
    await missing.model.start()
    precondition(missing.model.content == .problem(.cannotCreateWithoutTouchID))

    let old = Window(FakeApp(ready))
    old.app.error = .cannotCreatePasskeys
    await old.model.start()
    precondition(old.model.content == .problem(.cannotCreatePasskeys))
    for window in [algorithm, missing, old] {
      precondition(window.prompts.isEmpty && window.app.saved.isEmpty)
    }
  }),
]

/// The connection itself. Who may use it is up to `Peer`, which needs two signed
/// programs: see _tools/check_mac_peers.sh.
func testSocket(in folder: URL) async throws {
  print("• messages arrive whole, and broken ones are refused")
  let path = folder.appendingPathComponent(LocalSocket.name).path
  func refuses(_ problem: LocalSocket.Failure, _ body: () throws -> Void) {
    do {
      try body()
      fatalError("expected \(problem)")
    } catch {
      precondition(error as? LocalSocket.Failure == problem, "\(error)")
    }
  }
  refuses(.notConnected) { _ = try LocalSocket.connect(to: path) }
  refuses(.pathTooLong) { _ = try LocalSocket.connect(to: "/" + String(repeating: "a", count: 104)) }

  try Data().write(to: URL(fileURLWithPath: path))
  let server = try LocalSocket.listen(at: path)
  defer { server.close() }
  let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
  precondition(mode == 0o600)

  func pair() throws -> (LocalSocket, LocalSocket) {
    let client = try LocalSocket.connect(to: path)
    let accepted = LocalSocket(descriptor: accept(server.descriptor, nil, nil))
    accepted.ignoreSignal()
    accepted.setTimeout(1)
    client.setTimeout(1)
    return (client, accepted)
  }
  let (client, accepted) = try pair()
  // More than one read or write can move at once.
  let big = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) })
  async let sent: Void = Task.detached {
    try client.send(["method": "create", "arguments": ["id": big, "n": [-7]] as [String: Any]])
  }.value
  let received = try accepted.receive()
  try await sent
  let arguments = received["arguments"] as! [String: Any]
  precondition(arguments["id"] as? Data == big && arguments["n"] as? [Int] == [-7])
  refuses(.broken) { try client.send(["id": Data(count: LocalSocket.limit)]) }
  // Nothing to read in time, then a closed connection.
  refuses(.broken) { _ = try accepted.receive() }
  accepted.close()
  refuses(.broken) { _ = try client.receive() }
  client.close()

  for bytes in [[0, 0, 0, 0], [255, 255, 255, 255], [0, 0, 0, 2, 1, 2], [0, 0, 0, 9, 1]] as [[UInt8]] {
    let (client, accepted) = try pair()
    precondition(write(client.descriptor, bytes, bytes.count) == bytes.count)
    client.close()
    do {
      _ = try accepted.receive()
      fatalError("accepted \(bytes)")
    } catch {}
    accepted.close()
  }
}
