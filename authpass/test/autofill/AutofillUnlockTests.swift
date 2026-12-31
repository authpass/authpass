import AuthenticationServices
import Foundation
import LocalAuthentication

// Tests of the macOS AutoFill unlock code, without Touch ID, keychain, Flutter
// or a real vault. Run with _tools/test-macos-autofill.sh. One test for each
// requirement in docs/autofill/macos.md, and named after it.

@MainActor
final class World: SharedFiles {
  var current = SharedState(vaults: [vault("one"), vault("two")], lockMarker: Data([1]))
  var unreadable = false
  var prepared = true
  var reuseTime = Duration.seconds(60)
  var clock = Duration.seconds(1000)
  var asleep = Duration.zero
  var screenLocked = false
  var obstacle: AutofillProblem?
  var presences: [FakePresence] = []
  var readers: [FakeReader] = []
  var watchers: [Int: @MainActor () -> Void] = [:]
  var timers: [Int: (at: Duration, run: @MainActor () -> Void)] = [:]
  /// Finishes Touch ID at once. Otherwise a test does, to act in between.
  var touchAtOnce = true
  var configureReader: (FakeReader) -> Void = { _ in }
  private var nextID = 0

  lazy var unlock = AutofillUnlock(
    AutofillEnvironment(
      files: self,
      makePresence: { [unowned self] in
        let presence = FakePresence(world: self)
        presences.append(presence)
        return presence
      },
      makeReader: { [unowned self] in
        let reader = FakeReader()
        configureReader(reader)
        readers.append(reader)
        return reader
      },
      now: { [unowned self] in Moment(includingSleep: clock, awake: clock - asleep) },
      isScreenLocked: { [unowned self] in screenLocked },
      schedule: { [unowned self] delay, run in
        nextID += 1
        let id = nextID
        timers[id] = (clock + delay, run)
        return { [unowned self] in timers[id] = nil }
      }))

  static func vault(_ name: String, revision: String = "r1") -> SharedVault {
    SharedVault(
      fileUuid: name, name: "Vault \(name)", fileName: "vaults/\(name).kdbx",
      kdfFingerprint: "kdf-\(revision)", revision: "\(name)-\(revision)")
  }

  func state() throws -> SharedState {
    if unreadable { throw CocoaError(.fileReadNoPermission) }
    return current
  }
  func isPrepared() -> Bool { prepared }
  func reuse() -> Duration { reuseTime }
  func path(of vault: SharedVault) throws -> String { "/synthetic/\(vault.fileName)" }
  func watch(_ changed: @escaping @MainActor () -> Void) -> () -> Void {
    nextID += 1
    let id = nextID
    watchers[id] = changed
    return { [unowned self] in watchers[id] = nil }
  }

  func change(_ state: SharedState, notify: Bool = true) {
    current = state
    if notify { watchers.values.forEach { $0() } }
  }
  func lockAuthPass(notify: Bool = true) {
    change(SharedState(vaults: current.vaults, lockMarker: Data(UUID().uuidString.utf8)), notify: notify)
  }
  func closeDatabase(notify: Bool = true) {
    change(SharedState(vaults: [current.vaults[0]], lockMarker: current.lockMarker), notify: notify)
  }
  func pass(_ time: Duration, timers run: Bool = true) {
    clock += time
    if run {
      for (id, timer) in timers where timer.at <= clock {
        timers[id] = nil
        timer.run()
      }
    }
  }

  func unlocked() async throws -> AutofillRequest {
    let request = AutofillRequest(unlock)
    try await request.unlockVaults()
    return request
  }
  func fillWithoutPrompt() async -> Result<FilledCredential, AutofillProblem> {
    var filled: FilledCredential?
    do {
      try await unlock.fillWithoutPrompt(entry, sites: ["example.com"]) { filled = $0 }
    } catch {
      precondition(filled == nil)
      return .failure(error as! AutofillProblem)
    }
    return .success(filled!)
  }
  var openReaders: Int { readers.filter { !$0.stopped }.count }
}

@MainActor
final class FakePresence: PresenceCheck {
  private let world: World
  private var waiting: CheckedContinuation<Void, any Error>?
  var keysWaiting: CheckedContinuation<Void, Never>?
  var holdKeys = false
  private(set) var prompted = false
  private(set) var reason: TouchIDReason?
  private(set) var invalidated = false
  var staleKeys: Set<String> = []

  init(world: World) { self.world = world }

  func obstacle() -> AutofillProblem? { world.obstacle }
  func verify(_ reason: TouchIDReason) async throws {
    prompted = true
    self.reason = reason
    if invalidated { throw AutofillProblem.cancelled }
    if world.touchAtOnce { return }
    try await withCheckedThrowingContinuation { waiting = $0 }
  }
  func keys(for vaults: [SharedVault]) async throws -> [String: CachedKey] {
    precondition(!invalidated)
    if holdKeys { await withCheckedContinuation { keysWaiting = $0 } }
    return Dictionary(
      uniqueKeysWithValues: vaults.map {
        ($0.keyId, CachedKey(
          transformedKey: Data([7]),
          kdfFingerprint: staleKeys.contains($0.fileUuid) ? "old" : $0.kdfFingerprint))
      })
  }
  func invalidate() {
    invalidated = true
    finish(.cancelled)
  }
  var isWaiting: Bool { waiting != nil }
  func finish(_ problem: AutofillProblem? = nil) {
    guard let waiting else { return }
    self.waiting = nil
    if let problem { waiting.resume(throwing: problem) } else { waiting.resume() }
  }
}

@MainActor
final class FakeReader: VaultReader {
  var stopped = false
  var opened: [String] = []
  var openAnswer: Any?
  var failStart = false
  var fillAnswer: Any? = ["username": "ann", "password": "synthetic"]
  var signAnswer: Any? = [
    "credentialId": Data([1]), "userHandle": Data([2]), "authenticatorData": Data([3]),
    "signature": Data([4]),
  ]
  var errorCode: String?
  var calls: [(method: String, arguments: [String: Any])] = []
  /// Runs while Dart is "working", to change something meanwhile.
  var during: (() -> Void)?

  func start() throws { if failStart { throw CocoaError(.featureUnsupported) } }
  func open(_ vaults: [VaultToOpen]) async throws -> Any? {
    await Task.yield()
    during?()
    opened = vaults.map(\.vault.fileUuid)
    return openAnswer ?? opened.map { ["fileUuid": $0, "status": "open"] }
  }
  func call(_ method: String, _ arguments: [String: Any]) async throws -> Any? {
    precondition(!stopped, "used after it was stopped")
    calls.append((method, arguments))
    await Task.yield()
    during?()
    if stopped { throw ReaderError(code: "STOPPED") }
    if let errorCode { throw ReaderError(code: errorCode) }
    if method == "fillEntry" { return fillAnswer }
    if method == "fillCode" { return ["code": "012345"] }
    if method == "signPasskey" { return signAnswer }
    if method == "matchPasskeys" {
      // The module searches before hiding the username from the window.
      if arguments["query"] as? String == "nobody" { return [] }
      // The same entry as the first below: it has both.
      return [["fileUuid": "one", "uuid": "a", "label": "Here", "usernameHidden": true, "fileName": "One",
        "credentialId": Data([6])]]
    }
    return [
      ["fileUuid": "one", "uuid": "a", "label": "Here", "username": "ann", "fileName": "One", "quality": "host"],
      ["fileUuid": "one", "uuid": "b", "label": "Elsewhere", "username": NSNull(), "fileName": "One",
        "quality": NSNull()],
    ]
  }
  func stop() { stopped = true }
}

let entry = EntryID(file: "one", entry: "a")
let passkey = PasskeyQuery(site: "example.com", clientDataHash: Data([5]), allowed: [Data([1])])

@MainActor
func expect(
  _ problem: AutofillProblem, line: UInt = #line, _ action: () async throws -> Void
) async {
  do {
    try await action()
    fatalError("expected \(problem), but it worked", line: line)
  } catch {
    precondition(error as? AutofillProblem == problem, "expected \(problem), got \(error)", line: line)
  }
}

@MainActor
func until(line: UInt = #line, _ condition: () -> Bool) async {
  for _ in 0..<10_000 {
    if condition() { return }
    await Task.yield()
  }
  fatalError("never happened", line: line)
}

func service(
  _ identifier: String, _ type: ASCredentialServiceIdentifier.IdentifierType = .domain
) -> ASCredentialServiceIdentifier {
  ASCredentialServiceIdentifier(identifier: identifier, type: type)
}
/// `.app`, which only macOS 26.2 has a name for.
let appType = ASCredentialServiceIdentifier.IdentifierType(rawValue: 2)!

@MainActor
func model(
  _ world: World, _ purpose: AutofillSheetModel.Purpose = .choose,
  _ requester: Requester = Requester([service("example.com")]), passkey: PasskeyQuery? = nil,
  account: String? = nil,
  onCancel: @escaping () -> Void = {}, onSign: @escaping (SignedPasskey) -> Void = { _ in },
  onFill: @escaping (FilledCredential) -> Void = { _ in }
) -> AutofillSheetModel {
  AutofillSheetModel(
    request: AutofillRequest(world.unlock), purpose: purpose, requester: requester,
    passkey: passkey, account: account, onFill: onFill, onSign: onSign, onCancel: onCancel)
}

@MainActor
let tests: [(String, () async throws -> Void)] = [
  ("one Touch ID fills for the chosen time, and fills do not extend it", {
    let world = World()
    let first = try await world.unlocked()
    precondition(first.isUserVerified)
    first.finish()
    for _ in 0..<5 {
      world.pass(.seconds(11))
      guard case .success(let filled) = await world.fillWithoutPrompt() else { fatalError() }
      precondition(filled.username == "ann" && filled.password == "synthetic")
    }
    let second = try await world.unlocked()
    precondition(!second.isUserVerified, "the unlocked time is no Touch ID for this request")
    second.finish()
    world.pass(.seconds(5))
    precondition(world.openReaders == 0)
    let late = await world.fillWithoutPrompt()
    precondition(late == .failure(.expired))
    precondition(world.presences.count == 1)
  }),
  ("ask every time never answers another request", {
    let world = World()
    world.reuseTime = .zero
    let request = try await world.unlocked()
    let other = await world.fillWithoutPrompt()
    precondition(other == .failure(.expired))
    try await request.fill(entry, sites: ["example.com"]) { (_: FilledCredential) in }
    request.finish()
    precondition(world.openReaders == 0)
    _ = try await world.unlocked()
    precondition(world.presences.count == 2)
  }),
  ("a shorter time chosen in AuthPass applies at once", {
    let world = World()
    try await world.unlocked().finish()
    world.pass(.seconds(31))
    world.reuseTime = .seconds(30)
    world.change(world.current)
    precondition(world.openReaders == 0, "the vault is dropped, not only refused")
    let filled = await world.fillWithoutPrompt()
    precondition(filled == .failure(.expired))

    let longer = World()
    try await longer.unlocked().finish()
    longer.reuseTime = .seconds(300)
    longer.pass(.seconds(60), timers: false)
    let late = await longer.fillWithoutPrompt()
    precondition(late == .failure(.expired), "a longer time needs another Touch ID")
  }),
  ("the time starts at Touch ID, not when the vault is open", {
    let world = World()
    world.configureReader = { $0.during = { world.pass(.seconds(50)) } }
    let request = try await world.unlocked()
    world.readers[0].during = nil
    precondition(world.presences[0].invalidated, "the keys cannot be read again")
    request.finish()
    world.pass(.seconds(10), timers: false)
    let filled = await world.fillWithoutPrompt()
    precondition(filled == .failure(.expired))
  }),
  ("a request is only verified by its own Touch ID", {
    let world = World()
    let one = try await world.unlocked()
    precondition(one.isUserVerified)
    world.lockAuthPass()
    precondition(!one.isUserVerified)
    let two = try await world.unlocked()
    try await one.unlockVaults()
    precondition(two.isUserVerified && !one.isUserVerified && world.presences.count == 2)
    // Asking again on the same sheet does not keep an old answer either.
    try await two.unlockVaults()
    precondition(!two.isUserVerified)
  }),
  ("cancel stops a waiting Touch ID and cannot unlock anything afterwards", {
    let world = World()
    world.touchAtOnce = false
    let request = AutofillRequest(world.unlock)
    let unlocking = Task { try await request.unlockVaults() }
    await until { world.presences.first?.isWaiting == true }
    request.finish()
    precondition(world.presences[0].invalidated)
    await expect(.cancelled) { try await unlocking.value }
    precondition(world.openReaders == 0)
    await expect(.cancelled) { try await request.unlockVaults() }
    precondition(world.presences.count == 1)
    let filled = await world.fillWithoutPrompt()
    precondition(filled == .failure(.expired))
  }),
  ("cancel after Touch ID, while keys are read or databases open, unlocks nothing", {
    for whileOpening in [false, true] {
      let world = World()
      let request = AutofillRequest(world.unlock)
      if whileOpening {
        world.configureReader = { $0.during = { request.finish() } }
        await expect(.cancelled) { try await request.unlockVaults() }
      } else {
        world.touchAtOnce = false
        let unlocking = Task { try await request.unlockVaults() }
        await until { world.presences.first?.isWaiting == true }
        world.presences[0].holdKeys = true
        world.presences[0].finish()
        await until { world.presences[0].keysWaiting != nil }
        request.finish()
        world.presences[0].keysWaiting!.resume()
        await expect(.cancelled) { try await unlocking.value }
      }
      precondition(world.openReaders == 0)
      let filled = await world.fillWithoutPrompt()
      precondition(filled == .failure(.expired))
    }
  }),
  ("cancel while an entry is read fills nothing", {
    let world = World()
    let request = try await world.unlocked()
    world.readers[0].during = { request.finish() }
    await expect(.cancelled) {
      try await request.fill(entry, sites: ["example.com"]) { (_: FilledCredential) in
        fatalError("filled")
      }
    }
  }),
  ("every Touch ID error has its own message", {
    let codes: [(LAError.Code, AutofillProblem)] = [
      (.userCancel, .cancelled), (.systemCancel, .cancelled), (.appCancel, .cancelled),
      (.invalidContext, .cancelled), (.biometryLockout, .touchIDLockedOut),
      (.biometryNotEnrolled, .touchIDNotSetUp), (.passcodeNotSet, .touchIDNotSetUp),
      (.biometryNotAvailable, .touchIDMissing), (.biometryNotPaired, .touchIDDisconnected),
      (.biometryDisconnected, .touchIDDisconnected),
      (.authenticationFailed, .touchIDNotRecognized), (.notInteractive, .failed),
    ]
    for (code, problem) in codes {
      precondition(TouchIDPresence.problem(for: LAError(code)) == problem, "\(code)")
    }
    precondition(TouchIDPresence.problem(for: CocoaError(.fileNoSuchFile)) == .failed)
    for problem in AutofillProblem.allCases {
      precondition(!problem.title.isEmpty && !problem.message.isEmpty)
    }
  }),
  ("a second Unlock while Touch ID waits changes nothing", {
    let world = World()
    world.touchAtOnce = false
    let sheet = model(world)
    let first = Task { await sheet.start() }
    await until { world.presences.first?.isWaiting == true }
    await sheet.start()
    precondition(sheet.content == .working && world.presences.count == 1)
    world.presences[0].finish()
    await first.value
    precondition(sheet.content == .entries && sheet.rows.count == 2)
  }),
  ("texts are found, and a name cannot pose as a placeholder", {
    precondition(autofillText("Fill") == "Fill")
    let warning = autofillText("OtherSite", ["entry": "{site}", "site": "a.com"])
    precondition(warning.contains("“{site}”") && warning.contains("a.com"))
    let reversed = autofillText("OtherSite", ["entry": "x", "site": "{entry}"])
    precondition(reversed.contains("“x”") && reversed.contains("{entry}"))
    for problem in AutofillProblem.allCases {
      precondition(!(problem.title + problem.message).contains("macAutofillWindow"))
    }
  }),
  ("every error is shown, closes what was opened and can be closed", {
    for problem in AutofillProblem.allCases {
      let world = World()
      world.touchAtOnce = false
      var cancelled = false
      let sheet = model(world, onCancel: { cancelled = true })
      let started = Task { await sheet.start() }
      await until { world.presences.first?.isWaiting == true }
      world.presences[0].finish(problem)
      await started.value
      precondition(sheet.content == .problem(problem))
      precondition(world.openReaders == 0)
      sheet.cancel()
      precondition(cancelled)
    }
  }),
  ("no database, outdated keys, a failing engine and unreadable files are told apart", {
    let none = World()
    none.current = SharedState(vaults: [], lockMarker: nil)
    let sheet = model(none)
    await sheet.start()
    precondition(sheet.content == .problem(.noDatabases))
    // Turned on in System Settings, and AuthPass was not used since.
    none.prepared = false
    await sheet.start()
    precondition(sheet.content == .problem(.notPrepared))
    // Such a Mac never has a database to offer, but that is not the reason.
    none.obstacle = .touchIDMissing
    await sheet.start()
    precondition(sheet.content == .problem(.touchIDMissing))
    precondition(none.presences.allSatisfy { !$0.prompted })

    let outdated = World()
    outdated.touchAtOnce = false
    let request = AutofillRequest(outdated.unlock)
    let unlocking = Task { try await request.unlockVaults() }
    await until { outdated.presences.first?.isWaiting == true }
    outdated.presences[0].staleKeys = ["one", "two"]
    outdated.presences[0].finish()
    await expect(.outdatedKeys) { try await unlocking.value }

    let refused = World()
    refused.configureReader = { $0.openAnswer = [["fileUuid": "one", "status": "STALE_KEY"]] }
    await expect(.outdatedKeys) { _ = try await refused.unlocked() }

    let partly = World()
    partly.configureReader = {
      $0.openAnswer = [["fileUuid": "one", "status": "open"], ["fileUuid": "two", "status": "STALE_KEY"]]
    }
    let usable = try await partly.unlocked()
    precondition(usable.unavailable == ["Vault two"])

    let broken = World()
    broken.configureReader = { $0.failStart = true }
    await expect(.failed) { _ = try await broken.unlocked() }
    precondition(broken.openReaders == 0)

    let unreadable = World()
    unreadable.unreadable = true
    let failing = model(unreadable)
    await failing.start()
    precondition(failing.content == .problem(.failed))

    // Only a window which is all about a passkey blames the passkey.
    let query = PasskeyQuery(site: "example.com", clientDataHash: Data(), allowed: [])
    let list = model(unreadable, .choose, passkey: query)
    await list.start()
    precondition(list.content == .problem(.failed))
    let suggested = model(unreadable, .fill(entry), passkey: query)
    await suggested.start()
    precondition(suggested.content == .problem(.passkeyFailed))
  }),
  ("a request without UI never prompts, even if the time runs out right then", {
    let world = World()
    let locked = await world.fillWithoutPrompt()
    precondition(locked == .failure(.expired) && world.presences.isEmpty)

    try await world.unlocked().finish()
    world.readers[0].during = { world.pass(.seconds(60)) }
    let during = await world.fillWithoutPrompt()
    precondition(during == .failure(.expired))

    try await world.unlocked().finish()
    // The time is over, but the timer has not run yet.
    world.pass(.seconds(60), timers: false)
    let after = await world.fillWithoutPrompt()
    precondition(after == .failure(.expired))
    precondition(world.presences.count == 2 && world.openReaders == 0)
  }),
  ("an old timer cannot close a newly opened vault", {
    let world = World()
    try await world.unlocked().finish()
    let oldTimer = world.timers.values.first!.run
    world.lockAuthPass()
    try await world.unlocked().finish()
    oldTimer()
    precondition(world.readers.map(\.stopped) == [true, false])
    let filled = await world.fillWithoutPrompt()
    precondition((try? filled.get()) != nil)
  }),
  ("two requests at once do not disturb each other", {
    let world = World()
    world.touchAtOnce = false
    let one = AutofillRequest(world.unlock)
    let two = AutofillRequest(world.unlock)
    let first = Task { try await one.unlockVaults() }
    let second = Task { try await two.unlockVaults() }
    await until { world.presences.count == 2 && world.presences.allSatisfy(\.isWaiting) }
    world.presences[0].finish()
    try await first.value
    world.presences[1].finish()
    try await second.value
    // Each has its own vaults, and closing one sheet keeps the other going.
    _ = try await one.matches(for: ["example.com"])
    two.finish()
    _ = try await one.matches(for: ["example.com"])
    one.finish()
    precondition(world.openReaders == 1, "only the newest unlocked time is kept")

    let third = AutofillRequest(world.unlock)
    let fourth = AutofillRequest(world.unlock)
    world.lockAuthPass()
    let waiting = Task { try await third.unlockVaults() }
    let cancelled = Task { try await fourth.unlockVaults() }
    await until { world.presences.count == 4 && world.presences[3].isWaiting }
    fourth.finish()
    await expect(.cancelled) { try await cancelled.value }
    precondition(world.presences[2].isWaiting)
    world.presences[2].finish()
    try await waiting.value
  }),
  ("locking, closing a database, sleep and screen lock drop the vault at once", {
    let endings: [(String, (World) -> Void)] = [
      ("lock", { $0.lockAuthPass() }),
      ("close", { $0.closeDatabase() }),
      ("sleep or screen lock", { $0.unlock.interrupt() }),
    ]
    for (name, end) in endings {
      let world = World()
      let sheet = model(world)
      await sheet.start()
      precondition(sheet.content == .entries && sheet.rows.count == 2)
      end(world)
      precondition(world.openReaders == 0, name)
      precondition(sheet.rows.isEmpty && sheet.content == .problem(.expired), name)
      let filled = await world.fillWithoutPrompt()
      precondition(filled == .failure(.expired), name)
      precondition(world.presences.count == 1, name)
    }
  }),
  ("a missed notification is noticed before filling", {
    let changes: [(String, (World) -> Void)] = [
      ("lock", { $0.lockAuthPass(notify: false) }),
      ("close", { $0.closeDatabase(notify: false) }),
      ("unreadable", { $0.unreadable = true }),
      ("screen", { $0.screenLocked = true }),
      ("sleep", { $0.asleep += .seconds(5); $0.clock += .seconds(5) }),
    ]
    for (name, change) in changes {
      let world = World()
      try await world.unlocked().finish()
      change(world)
      let filled = await world.fillWithoutPrompt()
      precondition(filled == .failure(.expired), name)
      precondition(world.openReaders == 0, name)

      // Also in the moment the password is read.
      let busy = World()
      let request = try await busy.unlocked()
      busy.readers[0].during = { change(busy) }
      do {
        try await request.fill(entry, sites: ["example.com"]) { (_: FilledCredential) in
          fatalError(name)
        }
        fatalError(name)
      } catch {
        precondition([.expired, .changed].contains(error as? AutofillProblem), name)
      }

      let quiet = World()
      try await quiet.unlocked().finish()
      quiet.readers[0].during = { change(quiet) }
      let late = await quiet.fillWithoutPrompt()
      precondition(late == .failure(.expired) || late == .failure(.changed), name)
    }
  }),
  ("an open sheet ends with the unlocked time, even without its timer", {
    let world = World()
    let request = try await world.unlocked()
    world.pass(.seconds(59), timers: false)
    _ = try await request.matches(for: ["example.com"])
    world.pass(.seconds(1), timers: false)
    await expect(.expired) { _ = try await request.matches(for: ["example.com"]) }
    precondition(world.openReaders == 0)
  }),
  ("lock marker and databases are compared before and after Touch ID", {
    let changes: [((World) -> Void, AutofillProblem)] = [
      ({ $0.lockAuthPass(notify: false) }, .changed),
      ({ $0.closeDatabase(notify: false) }, .changed),
      ({ $0.unlock.interrupt() }, .expired),
      ({ $0.screenLocked = true }, .expired),
    ]
    for (change, problem) in changes {
      let world = World()
      world.touchAtOnce = false
      let request = AutofillRequest(world.unlock)
      let unlocking = Task { try await request.unlockVaults() }
      await until { world.presences.first?.isWaiting == true }
      change(world)
      world.presences[0].finish()
      await expect(problem) { try await unlocking.value }
      precondition(world.openReaders == 0 && world.readers[0].opened.isEmpty)

      let opening = World()
      opening.configureReader = { $0.during = { change(opening) } }
      await expect(problem) { _ = try await opening.unlocked() }
      precondition(opening.openReaders == 0)
    }
  }),
  ("changing the clock of the Mac changes nothing", {
    // The time comes from the kernel's uptime, which cannot be set.
    let before = Moment.now()
    try await Task.sleep(for: .milliseconds(20))
    let after = Moment.now()
    precondition(after.includingSleep - before.includingSleep >= .milliseconds(20))
    var base = mach_timebase_info()
    mach_timebase_info(&base)
    func duration(_ ticks: UInt64) -> Duration {
      .nanoseconds(Int64(Double(ticks) * Double(base.numer) / Double(base.denom)))
    }
    // Not corrected by the network's time, so they drift apart a little.
    let continuous = duration(mach_continuous_time()) - after.includingSleep
    let absolute = duration(mach_absolute_time()) - after.awake
    precondition(continuous >= .seconds(-1) && continuous < .seconds(1), "includes sleep")
    precondition(absolute >= .seconds(-1) && absolute < .seconds(1), "leaves sleep out")
    let world = World()
    try await world.unlocked().finish()
    world.clock -= .seconds(100)
    let filled = await world.fillWithoutPrompt()
    precondition(filled == .failure(.expired), "time going backwards ends it")
  }),
  ("a suggestion is only filled if the entry still matches the site", {
    let world = World()
    try await world.unlocked().finish()
    _ = await world.fillWithoutPrompt()
    precondition(world.readers[0].calls.last!.arguments["identifiers"] as? [String] == ["example.com"])
    world.readers[0].errorCode = "NO_MATCH"
    let refused = await world.fillWithoutPrompt()
    precondition(refused == .failure(.entryNotForSite))
    world.readers[0].errorCode = nil

    let granted = model(world, .fill(entry))
    await granted.start()
    let sent = world.readers[0].calls.last!
    precondition(sent.method == "fillEntry")
    precondition(sent.arguments["identifiers"] as? [String] == ["https://example.com"])
    world.readers[0].errorCode = "NO_MATCH"

    let sheet = model(world, .fill(entry), onFill: { _ in fatalError("filled") })
    await sheet.start()
    precondition(sheet.content == .problem(.entryNotForSite))
    world.readers[0].errorCode = nil
    await sheet.showEntries()
    precondition(sheet.content == .entries)
  }),
  ("showing the entries does not ask for Touch ID again", {
    let world = World()
    world.reuseTime = .zero
    world.configureReader = { $0.errorCode = "NO_MATCH" }
    let sheet = model(world, .fill(entry))
    await sheet.start()
    guard case .problem = sheet.content else { fatalError("filled") }
    world.readers[0].errorCode = nil
    await sheet.showEntries()
    precondition(sheet.content == .entries && sheet.rows.count == 2)
    precondition(world.presences.count == 1 && world.readers.count == 1)
    // Not after AuthPass was locked.
    world.readers[0].errorCode = "NO_MATCH"
    await sheet.pick(sheet.rows[0])
    guard case .problem = sheet.content else { fatalError("filled") }
    world.lockAuthPass()
    world.touchAtOnce = false
    let shown = Task { await sheet.showEntries() }
    await until { world.presences.count == 2 && world.presences[1].isWaiting }
    precondition(sheet.rows.isEmpty)
    sheet.cancel()
    await shown.value
  }),
  ("behind Touch ID the sheet names the site and the clicked account", {
    let world = World()
    world.touchAtOnce = false
    world.configureReader = { $0.errorCode = "NO_MATCH" }
    let sheet = model(world, .fill(entry), account: "ann")
    let started = Task { await sheet.start() }
    await until { world.presences.first?.isWaiting == true }
    precondition(sheet.content == .working)
    precondition(sheet.title == "Passwords for example.com" && sheet.account == "ann")
    world.presences[0].finish()
    await started.value
    world.readers[0].errorCode = nil
    // The list is not only about that account.
    await sheet.showEntries()
    precondition(sheet.content == .entries && sheet.account == nil)
    let query = PasskeyQuery(site: "login.example.com", clientDataHash: Data(), allowed: [])
    precondition(model(world, passkey: query).title == "Sign in to login.example.com")
  }),
  ("closing the sheet and filling both end the request", {
    for fills in [false, true] {
      let world = World()
      world.reuseTime = .zero
      var filled = 0
      let sheet = model(world, onFill: { _ in filled += 1 })
      await sheet.start()
      precondition(world.openReaders == 1)
      if fills { await sheet.pick(sheet.rows[0]) } else { sheet.cancel() }
      precondition(filled == (fills ? 1 : 0) && world.openReaders == 0)
    }
  }),
  ("an entry of another site needs a confirmation", {
    let world = World()
    var filled: [FilledCredential] = []
    let sheet = model(world, onFill: { filled.append($0) })
    await sheet.start()
    await sheet.pick(sheet.rows[1])
    precondition(filled.isEmpty && sheet.unconfirmed == sheet.rows[1])
    precondition(world.readers[0].calls.last!.method == "matchEntries")
    // One of this site needs none, but it is still checked.
    var picked = 0
    let matching = model(world, onFill: { _ in picked += 1 })
    await matching.start()
    await matching.pick(matching.rows[0])
    precondition(picked == 1)
    precondition(
      world.readers[0].calls.last!.arguments["identifiers"] as? [String] == ["https://example.com"])
    await sheet.confirm(sheet.rows[1])
    precondition(filled.count == 1)
    precondition(world.readers[0].calls.last!.arguments["identifiers"] == nil)
  }),
  ("an app without a name gets the whole list", {
    let world = World()
    var filled = 0
    let sheet = model(world, .choose, Requester([]), onFill: { _ in filled += 1 })
    await sheet.start()
    precondition(world.readers[0].calls.last!.method == "searchEntries")
    precondition(sheet.content == .entries)
    await sheet.pick(sheet.rows[1])
    precondition(filled == 1)
  }),
  ("the id of an app is never taken for a website", {
    for type in [appType, .URL] {
      let world = World()
      let app = Requester([service("TEAM.login.github.com", type)])
      precondition(app.sites.isEmpty && app.name == "TEAM.login.github.com")
      var filled = 0
      let sheet = model(world, .choose, app, onFill: { _ in filled += 1 })
      await sheet.start()
      precondition(world.readers[0].calls.last!.arguments["identifiers"] as? [String] == [])
      await sheet.pick(sheet.rows[1])
      precondition(filled == 0 && sheet.unconfirmed != nil)
      await sheet.confirm(sheet.rows[1])
      precondition(filled == 1)
    }
  }),
  ("every website is an address for Dart", {
    let expected = [
      ("example.com", "https://example.com", "example.com"),
      ("localhost", "https://localhost", "localhost"), ("nas", "https://nas", "nas"),
      ("::1", "https://[::1]", "::1"),
    ]
    for (domain, address, name) in expected {
      let site = Requester([service(domain)])
      precondition(site.sites == [address] && site.name == name, "\(site)")
    }
    let page = Requester([service("https://example.com/login?user=ann", .URL)])
    precondition(page.sites == ["https://example.com/login?user=ann"] && page.name == "example.com")
  }),
  ("an address Swift and Dart read differently is not a website", {
    let requester = Requester([service("https://evil.com\\@github.com/", .URL)])
    precondition(requester.sites.isEmpty && requester.name != "github.com")
  }),
  ("an unexpected answer never fills an empty user name or password", {
    let bad: [Any?] = [
      nil, NSNull(), "text", [:] as [String: Any], ["username": "ann"], ["password": "x"],
      ["username": "", "password": "x"], ["username": 1, "password": "x"],
      ["username": "ann", "password": 1],
    ]
    for answer in bad {
      let world = World()
      try await world.unlocked().finish()
      world.readers[0].fillAnswer = answer
      let filled = await world.fillWithoutPrompt()
      precondition(filled == .failure(.failed), "\(String(describing: answer))")
    }
    for password in [NSNull(), ""] as [Any] {
      await expect(.entryWithoutPassword) {
        _ = try FilledCredential(["username": "ann", "password": password])
      }
    }
    // Dart says explicitly that this entry has no user name.
    let passwordOnly = try FilledCredential(["username": NSNull(), "password": "x"])
    precondition(passwordOnly.username == "")

    let world = World()
    world.configureReader = { $0.openAnswer = "nonsense" }
    await expect(.failed) { _ = try await world.unlocked() }
  }),
  ("a code is filled like a password, and never together with one", {
    let world = World()
    var codes: [String] = []
    @MainActor func sheet(_ purpose: AutofillSheetModel.Purpose, _ requester: Requester) -> AutofillSheetModel {
      AutofillSheetModel(
        request: AutofillRequest(world.unlock), purpose: purpose, requester: requester,
        onFill: { _ in fatalError("filled a password") }, onFillCode: { codes.append($0.code) },
        onSign: { _ in fatalError("signed") }, onCancel: {})
    }
    let site = Requester([service("example.com")])
    let list = sheet(.choose, site)
    precondition(list.title == "One-time codes for example.com", list.title)
    precondition(sheet(.choose, Requester([])).title == "One-time codes (TOTP)")
    await list.start()
    precondition(world.presences[0].reason == .fillCode)
    let shown = world.readers[0].calls.last!
    precondition(shown.method == "matchEntries" && shown.arguments["codes"] as? Bool == true)
    list.searchText = "here"
    await list.search()
    let searched = world.readers[0].calls.last!
    precondition(searched.method == "searchEntries" && searched.arguments["codes"] as? Bool == true)
    await list.pick(list.rows[0])
    let picked = world.readers[0].calls.last!
    precondition(picked.method == "fillCode" && codes == ["012345"])
    precondition(picked.arguments["identifiers"] as? [String] == ["https://example.com"])

    // The unlocked time counts, as for a password.
    let suggested = sheet(.fill(entry), site)
    await suggested.start()
    precondition(codes == ["012345", "012345"] && world.presences.count == 1)
    var silent: FilledCode?
    try await world.unlock.fillWithoutPrompt(entry, sites: ["example.com"]) { silent = $0 }
    precondition(silent?.code == "012345")

    // An entry of another site asks first.
    let other = sheet(.choose, site)
    await other.start()
    await other.pick(other.rows[1])
    precondition(other.unconfirmed != nil && codes.count == 2)

    for answer in [
      nil, NSNull(), [:], ["code": NSNull()], ["code": ""], ["code": "12345"], ["code": "12345a"],
      ["code": "１２３４５６"], ["code": "12345678901"], ["password": "123456"],
    ] as [Any?] {
      await expect(.failed) { _ = try FilledCode(answer) }
    }
  }),
  ("every passkey asks for Touch ID, also within the unlocked time", {
    let world = World()
    try await world.unlocked().finish()
    precondition(world.presences[0].reason == .fillPassword)
    for count in 2...3 {
      var signed: [SignedPasskey] = []
      let sheet = model(world, .fill(entry), passkey: passkey, onSign: { signed.append($0) })
      await sheet.start()
      precondition(signed.count == 1 && world.presences.count == count)
      precondition(world.presences.last!.reason == .signIn)
      precondition(signed[0].credentialID == Data([1]) && signed[0].userHandle == Data([2]))
      precondition(signed[0].authenticatorData == Data([3]) && signed[0].signature == Data([4]))
      let sent = world.readers.last!.calls.last!
      precondition(sent.method == "signPasskey" && sent.arguments.count == 5)
      precondition(sent.arguments["rpId"] as? String == "example.com")
      precondition(sent.arguments["allowed"] as? [Data] == [Data([1])])
      precondition(sent.arguments["clientDataHash"] as? Data == Data([5]))
      precondition(sent.arguments["fileUuid"] as? String == "one")
      precondition(sent.arguments["uuid"] as? String == "a")
    }
    precondition(world.openReaders == 1, "only the newest unlocked time is kept")
  }),
  ("nothing signs without a Touch ID for this very request", {
    let world = World()
    try await world.unlocked().finish()
    let request = try await world.unlocked()
    precondition(request.isUnlocked && !request.isUserVerified)
    await expect(.expired) {
      try await request.sign(passkey, with: entry) { _ in fatalError("signed") }
    }
    precondition(!world.readers[0].calls.contains { $0.method == "signPasskey" })

    world.touchAtOnce = false
    let sheet = model(world, .fill(entry), passkey: passkey, onSign: { _ in fatalError("signed") })
    let started = Task { await sheet.start() }
    await until { world.presences.count == 2 && world.presences[1].isWaiting }
    world.presences[1].finish(.cancelled)
    await started.value
    precondition(sheet.content == .problem(.cancelled))
  }),
  ("a Touch ID signs for a minute, however long passwords stay unlocked", {
    let world = World()
    world.reuseTime = .seconds(300)
    let request = AutofillRequest(world.unlock)
    try await request.unlockVaults(forPasskey: true)
    world.pass(.seconds(59))
    var signed = 0
    try await request.sign(passkey, with: entry) { _ in signed += 1 }
    precondition(signed == 1)
    world.pass(.seconds(1))
    await expect(.expired) {
      try await request.sign(passkey, with: entry) { _ in fatalError("signed") }
    }
    precondition(request.isUnlocked)
  }),
  ("closing the sheet or locking while a passkey signs answers nothing", {
    let endings: [((World, AutofillRequest) -> Void, AutofillProblem)] = [
      ({ $1.finish() }, .cancelled),
      ({ world, _ in world.lockAuthPass() }, .expired),
      ({ world, _ in world.lockAuthPass(notify: false) }, .changed),
      ({ world, _ in world.unlock.interrupt() }, .expired),
      ({ world, _ in world.screenLocked = true }, .expired),
    ]
    for (end, problem) in endings {
      let world = World()
      let request = AutofillRequest(world.unlock)
      try await request.unlockVaults(forPasskey: true)
      precondition(request.isUserVerified)
      world.readers[0].during = { end(world, request) }
      await expect(problem) {
        try await request.sign(passkey, with: entry) { _ in fatalError("signed") }
      }
    }
  }),
  ("a passkey that is gone and an unexpected answer sign nothing", {
    let gone = World()
    gone.configureReader = { $0.errorCode = "NO_MATCH" }
    let sheet = model(gone, .fill(entry), passkey: passkey, onSign: { _ in fatalError("signed") })
    await sheet.start()
    precondition(sheet.content == .problem(.passkeyNotFound))
    // A list could offer a password, which cannot answer this request.
    precondition(AutofillProblem.passkeyNotFound.action == .none)

    let whole: [String: Any] = [
      "credentialId": Data([1]), "userHandle": Data([2]), "authenticatorData": Data([3]),
      "signature": Data([4]),
    ]
    var bad: [Any?] = [nil, NSNull(), "text", [:] as [String: Any]]
    for key in whole.keys {
      for value in [Data(), "text", NSNull()] as [Any] {
        bad.append(whole.merging([key: value]) { $1 })
      }
    }
    for answer in bad {
      let world = World()
      world.configureReader = { $0.signAnswer = answer }
      let sheet = model(world, .fill(entry), passkey: passkey, onSign: { _ in fatalError("signed") })
      await sheet.start()
      precondition(sheet.content == .problem(.passkeyFailed), "\(String(describing: answer))")
    }
  }),
  ("the list shows passkeys first, and passwords as before", {
    let world = World()
    var signed = 0
    var filled = 0
    let sheet = model(
      world, passkey: passkey, onSign: { _ in signed += 1 }, onFill: { _ in filled += 1 })
    await sheet.start()
    precondition(sheet.rows.map(\.id.isPasskey) == [true, false, false])
    // One entry with both is two rows.
    precondition(sheet.rows[0].id.entry == sheet.rows[1].id.entry && sheet.rows[0].id != sheet.rows[1].id)
    precondition(Set(sheet.rows.map(\.id)).count == 3)

    for (text, count) in [("HOME here", 1), ("nobody", 0), ("  ", 1)] {
      sheet.searchText = text
      await sheet.search()
      let call = world.readers[0].calls.last!
      precondition(call.method == "matchPasskeys")
      precondition(call.arguments["query"] as? String == text.trimmingCharacters(in: .whitespaces))
      precondition(sheet.rows.filter(\.id.isPasskey).count == count, text)
      if count == 1 {
        precondition(sheet.rows[0].isUsernameHidden && sheet.rows[0].username.isEmpty)
      }
    }
    await sheet.pick(sheet.rows[2])
    precondition(sheet.unconfirmed != nil && signed == 0 && filled == 0)
    sheet.unconfirmed = nil
    await sheet.pick(sheet.rows[0])
    precondition(signed == 1 && filled == 0 && world.presences.count == 1)
    // Only the passkey of that row, although the site accepts another one.
    precondition(world.readers[0].calls.last!.arguments["allowed"] as? [Data] == [Data([6])])

    // Without a passkey request there is no passkey to offer.
    let passwords = model(world)
    await passwords.start()
    precondition(!passwords.rows.contains(where: \.id.isPasskey))
  }),
  ("record ids are the file and the entry", {
    precondition(EntryID(recordIdentifier: "one:a") == entry)
    for id in [nil, "", "one", ":a", "one:"] {
      precondition(EntryID(recordIdentifier: id) == nil)
    }
  }),
  ("the files of the app are read and watched", {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let files = AutofillFiles(folder: folder)
    func write(_ name: String, _ text: String) throws {
      try Data(text.utf8).write(to: folder.appendingPathComponent(name), options: .atomic)
    }
    let empty = try files.state()
    precondition(empty == SharedState(vaults: [], lockMarker: nil))
    precondition(files.reuse() == .seconds(60))
    precondition(!files.isPrepared())
    try write(AutofillFiles.switchedOnName, "")
    precondition(files.isPrepared())
    for (text, seconds) in [
      ("{\"reuseSeconds\":0}", 0), ("{\"reuseSeconds\":300}", 300), ("{\"reuseSeconds\":99999}", 0),
      ("{\"reuseSeconds\":-1}", 0), ("broken", 0),
    ] {
      try write(AutofillFiles.settingsName, text)
      precondition(files.reuse() == .seconds(seconds), text)
    }

    var changes = 0
    let stop = files.watch { changes += 1 }
    try write(AutofillFiles.lockMarkerName, "marker")
    for _ in 0..<100 where changes == 0 { try await Task.sleep(for: .milliseconds(10)) }
    precondition(changes > 0, "the lock was not noticed")
    stop()

    try write(
      AutofillFiles.manifestName,
      #"{"version":1,"entries":[{"fileUuid":"one","name":"One","fileName":"vaults/a.kdbx","updatedAt":1,"kdfFingerprint":"k"}]}"#)
    let state = try files.state()
    precondition(state.lockMarker != nil && state.vaults[0].keyId == "one")
    // All the app can change on a full disk is the date.
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: 1_000_000)],
      ofItemAtPath: folder.appendingPathComponent(AutofillFiles.lockMarkerName).path)
    let touched = try files.state()
    precondition(touched != state)
    let path = try files.path(of: state.vaults[0])
    precondition(path == folder.path + "/vaults/a.kdbx")
    let outside = SharedVault(
      fileUuid: "one", name: "", fileName: "../../x.kdbx", kdfFingerprint: "", revision: nil)
    await expect(.failed) { _ = try files.path(of: outside) }
    try write(AutofillFiles.manifestName, #"{"version":2,"entries":[]}"#)
    await expect(.failed) { _ = try files.state() }
    try write(AutofillFiles.manifestName, "broken")
    precondition((try? files.state()) == nil)
  }),
]

@main
struct AutofillUnlockTests {
  @MainActor
  static func main() async throws {
    for (name, test) in tests {
      print("•", name)
      try await test()
    }
    for (name, test) in newPasskeyTests {
      print("•", name)
      try await test()
    }
    testDisplayName()
    try await testSocket(in: URL(fileURLWithPath: CommandLine.arguments[1]))
    print("\(tests.count + newPasskeyTests.count + 3) tests passed")
  }
}
