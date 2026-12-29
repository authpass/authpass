import CryptoKit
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
  var error: (any Error)?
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
  ("the only database that can take it is named if others are open", {
    let window = Window(FakeApp(OpenVaults(isOpen: true, vaults: [one], hasToAsk: true)))
    await window.model.start()
    precondition(window.model.content == .form && window.model.vault == one)
    precondition(window.prompts.isEmpty && window.app.saved.isEmpty)
    await window.model.create()
    precondition(window.app.saved[0].vault == one && window.results == ["created"])
  }),
  ("only an explicit false can skip the vault question", {
    var answer: [String: Any] = ["isOpen": true, "vaults": [["id": one.id, "name": one.name]]]
    for choice: Any? in [nil, "false", 0, true] {
      answer["choose"] = choice
      let window = Window(FakeApp(try OpenVaults.decode(answer)))
      await window.model.start()
      precondition(window.model.content == .form && window.model.vault == one)
      precondition(window.prompts.isEmpty && window.app.saved.isEmpty)
    }
    answer["choose"] = false
    let decoded = try OpenVaults.decode(answer)
    precondition(decoded == ready)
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
  ("an app which cannot be verified gets time, but not forever", {
    let window = Window(FakeApp(ready))
    window.app.error = AppNotVerified()
    window.onPause = { [unowned window] in
      precondition(window.model.content == .waiting(isOpen: false))
    }
    await window.model.start()
    precondition(window.model.content == .problem(.passkeyFailed))
    precondition(window.app.asked == NewPasskeyModel.patience && window.prompts.isEmpty)

    // The user opens AuthPass, and it repairs the connection.
    window.onPause = { [unowned window] in
      if window.pauses == 40 { window.app.error = nil }
    }
    await window.model.start()
    precondition(window.model.content == .form && window.prompts.isEmpty)

    // Any answer starts the time again.
    let unsteady = Window(FakeApp(.none))
    unsteady.app.error = AppNotVerified()
    unsteady.onPause = { [unowned unsteady] in
      unsteady.app.error = unsteady.pauses % 20 == 0 ? nil : AppNotVerified()
      if unsteady.pauses == 100 { unsteady.app.open = [ready] }
    }
    await unsteady.model.start()
    precondition(unsteady.model.content == .form && unsteady.pauses == 100)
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
    old.app.error = AutofillProblem.cannotCreatePasskeys
    await old.model.start()
    precondition(old.model.content == .problem(.cannotCreatePasskeys))
    for window in [algorithm, missing, old] {
      precondition(window.prompts.isEmpty && window.app.saved.isEmpty)
    }
  }),
]

/// The connection itself. The keychain and `Peer` need signed programs: see
/// _tools/check_mac_peers.sh.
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
    var client = try LocalSocket.connect(to: path)
    var accepted = LocalSocket(descriptor: accept(server.descriptor, nil, nil))
    accepted.ignoreSignal()
    accepted.setTimeout(1)
    client.setTimeout(1)
    return (client, accepted)
  }
  let (client, accepted) = try pair()
  // More than one read or write can move at once.
  let big = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) })
  async let sent: Void = Task.detached { try client.send(big) }.value
  let received = try accepted.receive()
  try await sent
  precondition(received == big)
  refuses(.broken) { try client.send(Data(count: LocalSocket.limit + 1)) }
  // Nothing to read in time, then a closed connection.
  refuses(.broken) { _ = try accepted.receive() }
  accepted.close()
  refuses(.broken) { _ = try client.receive() }
  client.close()

  for bytes in [[0, 0, 0, 0], [255, 255, 255, 255], [0, 0, 0, 9, 1]] as [[UInt8]] {
    let (client, accepted) = try pair()
    precondition(write(client.descriptor, bytes, bytes.count) == bytes.count)
    client.close()
    do {
      _ = try accepted.receive()
      fatalError("accepted \(bytes)")
    } catch {}
    accepted.close()
  }

  // One byte at a time does not extend the time.
  do {
    let (client, accepted) = try pair()
    let writer = Task.detached {
      _ = write(client.descriptor, [0, 0, 1, 0] as [UInt8], 4)
      for _ in 0..<20 {
        try? await Task.sleep(for: .milliseconds(200))
        _ = write(client.descriptor, [1] as [UInt8], 1)
      }
    }
    let start = ContinuousClock.now
    refuses(.broken) { _ = try accepted.receive() }
    precondition(ContinuousClock.now - start < .seconds(2))
    accepted.close()
    await writer.value
    client.close()
  }
  try await testConversation(pair)
}

private func testConversation(_ pair: () throws -> (LocalSocket, LocalSocket)) async throws {
  print("• only whoever has the key can ask or answer, and only once")
  let key = SymmetricKey(size: .bits256)
  let stranger = SymmetricKey(size: .bits256)

  func isNotAuthentic(_ result: Result<Void, any Error>) -> Bool {
    guard case .failure(let error) = result else { return false }
    return error as? LocalSocket.Failure == .notAuthentic
  }
  /// Runs the extension's side meanwhile.
  func asking(_ socket: LocalSocket, _ key: SymmetricKey) -> Task<Data?, any Error> {
    Task.detached {
      let answer = try SecureConversation.ask(
        ["method": "create", "arguments": ["id": Data([1, 2])]], over: socket, key: key)
      return answer["credentialId"] as? Data
    }
  }

  // The real two.
  var (client, app) = try pair()
  var asked = asking(client, key)
  let heard = try SecureConversation.listen(on: app, key: key)
  precondition(heard.question["method"] as? String == "create")
  precondition((heard.question["arguments"] as? [String: Any])?["id"] as? Data == Data([1, 2]))
  try heard.conversation.answer(["credentialId": Data([7])], within: 1)
  let answered = try await asked.value
  precondition(answered == Data([7]))
  client.close()
  app.close()

  // Saving takes longer than the time the question had.
  (client, app) = try pair()
  client.setTimeout(10)
  asked = asking(client, key)
  let slow = try SecureConversation.listen(on: app, key: key)
  try await Task.sleep(for: .milliseconds(1200))
  try slow.conversation.answer(["credentialId": Data([8])], within: 1)
  let late = try await asked.value
  precondition(late == Data([8]))
  client.close()
  app.close()

  // Somebody in between can pass everything on, but what they record is no
  // answer to the next question.
  do {
    let (asker, near) = try pair()
    let (far, real) = try pair()
    asked = asking(asker, key)
    let answering = Task.detached {
      try SecureConversation.listen(on: real, key: key).conversation.answer(
        ["credentialId": Data([9])], within: 1)
    }
    let start = try far.receive()
    try near.send(start)
    try far.send(near.receive())
    let recorded = try far.receive()
    try near.send(recorded)
    let passedOn = try await asked.value
    precondition(passedOn == Data([9]))
    try await answering.value
    for socket in [asker, near, far, real] { socket.close() }

    (client, app) = try pair()
    asked = asking(client, key)
    try app.send(start)
    _ = try app.receive()
    try app.send(recorded)
    let result = await asked.result.map { _ in }
    precondition(isNotAuthentic(result))
    client.close()
    app.close()
  }

  // A stranger asks.
  (client, app) = try pair()
  asked = asking(client, stranger)
  precondition(
    isNotAuthentic(Result { _ = try SecureConversation.listen(on: app, key: key) }))
  app.close()
  _ = await asked.result
  client.close()

  // A stranger answers. It cannot read the question, so it makes something up,
  // or sends the question back.
  for echo in [false, true] {
    (client, app) = try pair()
    asked = asking(client, key)
    try app.send(Data(count: 32))
    let secret = try app.receive()
    precondition(secret.range(of: Data("create".utf8)) == nil)
    try app.send(echo ? Data(secret.dropFirst(32)) : Data(count: 64))
    let result = await asked.result.map { _ in }
    precondition(isNotAuthentic(result))
    client.close()
    app.close()
  }

  // A recorded question.
  (client, app) = try pair()
  asked = asking(client, key)
  try app.send(Data(count: 32))
  let recorded = try app.receive()
  app.close()
  _ = await asked.result
  client.close()
  (client, app) = try pair()
  try client.send(recorded)
  precondition(
    isNotAuthentic(Result { _ = try SecureConversation.listen(on: app, key: key) }))
  client.close()
  app.close()
}

/// The same cases as in test/autofill/mac_passkeys_test.dart.
func testDisplayName() {
  print("• account names cannot hide or reorder anything")
  for (name, shown) in [
    ("ann@example.com", "ann@example.com"), (" ann\n", "ann"),
    ("ann\u{202e}moc.elpmaxe", "annmoc.elpmaxe"), ("a\u{61c}n\u{2028}n\u{feff}", "ann"),
    ("Zoë 👩‍💻", "Zoë 👩‍💻"), ("\u{200b}an\u{2060}n\u{200b}", "ann"), (String(repeating: "👍", count: 120), String(repeating: "👍", count: 100)),
  ] {
    precondition(displayName(name) == shown, name)
  }
}
