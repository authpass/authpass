import Foundation

// Deciding when AuthPass may fill. Everything here is plain Swift without
// Touch ID, the keychain or Flutter, so test/autofill/AutofillUnlockTests.swift
// runs it with stand-ins for all three.
//
// One Touch ID creates one `UnlockedSession` with its own Dart engine. Sessions
// share nothing, so a timer or a request can only ever end its own.

/// Why a request was not answered. The sheet has a message for each.
enum AutofillProblem: Error, Equatable, CaseIterable {
  /// The user closed the Touch ID prompt or the sheet.
  case cancelled
  /// AuthPass was not used since the user turned it on in System Settings.
  case notPrepared
  /// AuthPass shares no database: none is open there, or none is switched on.
  case noDatabases
  /// The cached keys do not open the databases any more.
  case outdatedKeys
  /// AuthPass was locked, or its databases changed, while this was running.
  case changed
  /// The unlocked time is over.
  case expired
  case touchIDMissing
  case touchIDNotSetUp
  case touchIDLockedOut
  case touchIDDisconnected
  case touchIDNotRecognized
  /// The entry is gone, or does not belong to this site.
  case entryNotForSite
  case entryWithoutPassword
  /// The passkey was removed, or the site does not accept it.
  case passkeyNotFound
  /// Only the app can write to a database, and before macOS 15 there is no safe
  /// way to ask it.
  case cannotCreatePasskeys
  /// Without Touch ID nothing can verify the user for a new passkey.
  case cannotCreateWithoutTouchID
  /// The website does not accept the kind of key AuthPass creates.
  case passkeyNotAccepted
  /// The account has a passkey already, which the website did not mention.
  case passkeyExists
  /// The app did not confirm that the new passkey is in the database.
  case passkeyNotSaved
  /// Like `failed`, in a window which is about a passkey.
  case passkeyFailed
  case failed
}

// MARK: - what the unlock code needs from outside

/// A database the app shares, as listed in its manifest.
struct SharedVault: Decodable, Equatable {
  let fileUuid: String
  let name: String
  let fileName: String
  let kdfFingerprint: String
  let revision: String?

  /// The keychain account suffix. Same rule as `AutofillManifestEntry.keyId`.
  var keyId: String { revision ?? fileUuid }
}

/// What the app says right now. Any difference ends the unlocked time.
struct SharedState: Equatable {
  let vaults: [SharedVault]
  /// Replaced by the app whenever the user locks it.
  let lockMarker: Data?
}

struct CachedKey {
  let transformedKey: Data
  let kdfFingerprint: String
}

/// A database together with the key that opens it.
struct VaultToOpen {
  let vault: SharedVault
  let path: String
  let transformedKey: Data
}

/// Time since the Mac started. The user cannot change either value.
struct Moment {
  let includingSleep: Duration
  let awake: Duration

  static func now() -> Moment {
    Moment(
      includingSleep: .nanoseconds(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)),
      awake: .nanoseconds(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
  }
}

/// The app group folder.
@MainActor
protocol SharedFiles: AnyObject {
  func state() throws -> SharedState
  /// Whether AuthPass has noticed that it was turned on in System Settings.
  func isPrepared() -> Bool
  /// How long one Touch ID is good for. Zero asks every time.
  func reuse() -> Duration
  func path(of vault: SharedVault) throws -> String
  /// Calls back after the app changed something, until the result is called.
  func watch(_ changed: @escaping @MainActor () -> Void) -> () -> Void
}

/// What the user confirms, for the text of the prompt.
enum TouchIDReason {
  case fillPassword
  case fillCode
  case signIn
  case createPasskey
}

/// One Touch ID prompt, and the keys it releases.
@MainActor
protocol PresenceCheck: AnyObject {
  /// Why Touch ID cannot work on this Mac right now. Shows nothing.
  func obstacle() -> AutofillProblem?
  func verify(_ reason: TouchIDReason) async throws
  func keys(for vaults: [SharedVault]) async throws -> [String: CachedKey]
  /// Closes a waiting prompt. The keys cannot be read afterwards.
  func invalidate()
}

/// The Dart code that decrypts and searches the databases.
@MainActor
protocol VaultReader: AnyObject {
  func start() throws
  func open(_ vaults: [VaultToOpen]) async throws -> Any?
  func call(_ method: String, _ arguments: [String: Any]) async throws -> Any?
  /// Drops everything it decrypted. A call still running fails.
  func stop()
}

struct ReaderError: Error {
  let code: String
}

@MainActor
struct AutofillEnvironment {
  let files: any SharedFiles
  let makePresence: () -> any PresenceCheck
  let makeReader: () -> any VaultReader
  let now: () -> Moment
  let isScreenLocked: () -> Bool
  /// Runs the block later, unless the result is called first.
  let schedule: (Duration, @escaping @MainActor () -> Void) -> () -> Void
}

// MARK: - what the Dart code answers

/// Which entry a suggestion stands for: the file and the entry in it.
/// Same format as `AutofillIdentities.recordIdentifier` in the app.
struct EntryID: Hashable {
  let file: String
  let entry: String

  init(file: String, entry: String) {
    self.file = file
    self.entry = entry
  }

  init?(recordIdentifier: String?) {
    guard let recordIdentifier, let colon = recordIdentifier.firstIndex(of: ":") else {
      return nil
    }
    let file = recordIdentifier[..<colon]
    let entry = recordIdentifier[recordIdentifier.index(after: colon)...]
    guard !file.isEmpty, !entry.isEmpty else { return nil }
    self.init(file: String(file), entry: String(entry))
  }
}

struct EntryRow: Identifiable, Equatable {
  /// One entry can have a password and a passkey, and then has two rows.
  struct ID: Hashable {
    let entry: EntryID
    let isPasskey: Bool
  }

  let id: ID
  let label: String
  let username: String
  /// It has one, but the user protected it in the vault.
  let isUsernameHidden: Bool
  let database: String
  let matchesSite: Bool
  /// Of a passkey. Signing must not use any other.
  let credentialID: Data?

  init?(_ answer: Any?, isPasskey: Bool = false) {
    guard let fields = answer as? [String: Any],
      let file = fields["fileUuid"] as? String,
      let entry = fields["uuid"] as? String
    else { return nil }
    credentialID = fields["credentialId"] as? Data
    if isPasskey, credentialID?.isEmpty != false { return nil }
    id = ID(entry: EntryID(file: file, entry: entry), isPasskey: isPasskey)
    label = fields["label"] as? String ?? ""
    username = fields["username"] as? String ?? ""
    isUsernameHidden = fields["usernameHidden"] as? Bool ?? false
    database = fields["fileName"] as? String ?? ""
    matchesSite = fields["quality"] is String
  }
}

/// What the Dart code answers when an entry is filled.
protocol FilledAnswer: Equatable {
  /// The method which answers with it.
  static var method: String { get }
  init(_ answer: Any?) throws
}

/// The current one-time code (TOTP) of an entry. The seed stays in Dart.
struct FilledCode: FilledAnswer {
  static let method = "fillCode"
  let code: String

  init(_ answer: Any?) throws {
    guard let code = (answer as? [String: Any])?["code"] as? String,
      (6...10).contains(code.utf8.count), code.utf8.allSatisfy({ (48...57).contains($0) })
    else { throw AutofillProblem.failed }
    self.code = code
  }
}

struct FilledCredential: FilledAnswer {
  static let method = "fillEntry"
  let username: String
  let password: String

  /// Only fills what Dart explicitly answered. An entry without a user name says
  /// so with null. Anything missing or of another type is an error, never "".
  init(_ answer: Any?) throws {
    guard let fields = answer as? [String: Any],
      let username = fields["username"], let password = fields["password"]
    else { throw AutofillProblem.failed }
    if password is NSNull {
      throw AutofillProblem.entryWithoutPassword
    }
    guard let password = password as? String else { throw AutofillProblem.failed }
    guard !password.isEmpty else { throw AutofillProblem.entryWithoutPassword }
    if username is NSNull {
      self.username = ""
    } else if let username = username as? String, !username.isEmpty {
      self.username = username
    } else {
      throw AutofillProblem.failed
    }
    self.password = password
  }
}

/// A sign-in with a passkey. macOS has checked that the website or app may ask
/// for this site.
struct PasskeyQuery: Equatable {
  /// The `rpId`.
  let site: String
  let clientDataHash: Data
  /// The credential ids the site accepts. Empty if it accepts any.
  let allowed: [Data]

  fileprivate var arguments: [String: Any] { ["rpId": site, "allowed": allowed] }
}

struct SignedPasskey: Equatable {
  let credentialID: Data
  let userHandle: Data
  let authenticatorData: Data
  let signature: Data

  init(_ answer: Any?) throws {
    guard let fields = answer as? [String: Any],
      let credentialID = fields["credentialId"] as? Data, !credentialID.isEmpty,
      let userHandle = fields["userHandle"] as? Data, !userHandle.isEmpty,
      let authenticatorData = fields["authenticatorData"] as? Data, !authenticatorData.isEmpty,
      let signature = fields["signature"] as? Data, !signature.isEmpty
    else { throw AutofillProblem.failed }
    self.credentialID = credentialID
    self.userHandle = userHandle
    self.authenticatorData = authenticatorData
    self.signature = signature
  }
}

// MARK: - one unlocked time

/// The databases opened after one Touch ID. Ends once and never comes back.
@MainActor
final class UnlockedSession {
  /// With "ask every time" the sheet that was unlocked still needs some time.
  static let singleUse: Duration = .seconds(60)

  private let environment: AutofillEnvironment
  private let state: SharedState
  private let since: Moment
  private let lifetime: Duration
  private var reader: (any VaultReader)?
  private var cancelTimer: (() -> Void)?
  private var stopWatching: (() -> Void)?
  private var users: [ObjectIdentifier: () -> Void] = [:]

  /// Shared databases that did not open, for a hint in the list.
  let unavailable: [String]
  /// Whether another request may use it without Touch ID.
  let isReusable: Bool

  init(
    environment: AutofillEnvironment, state: SharedState, since: Moment, reuse: Duration,
    reader: any VaultReader, unavailable: [String]
  ) {
    self.environment = environment
    self.state = state
    self.since = since
    self.reader = reader
    self.unavailable = unavailable
    isReusable = reuse > .zero
    lifetime = isReusable ? reuse : Self.singleUse
    let left = lifetime - (environment.now().includingSleep - since.includingSleep)
    cancelTimer = environment.schedule(left) { [weak self] in self?.end() }
    stopWatching = environment.files.watch { [weak self] in _ = self?.check() }
  }

  /// Asks again whether filling is still allowed, and ends the session if not.
  /// Called before and after everything that waits, not only by the timer.
  func check() -> AutofillProblem? {
    guard reader != nil else { return .expired }
    let now = environment.now()
    let elapsed = now.includingSleep - since.includingSleep
    let slept = elapsed - (now.awake - since.awake)
    // A shorter time chosen in AuthPass applies at once, a longer one does not.
    let allowed = isReusable ? min(lifetime, environment.files.reuse()) : lifetime
    let problem: AutofillProblem?
    if elapsed < .zero || elapsed >= allowed || slept > .seconds(1) || environment.isScreenLocked() {
      problem = .expired
    } else if (try? environment.files.state()) != state {
      problem = .changed
    } else {
      problem = nil
    }
    if problem != nil {
      end()
    }
    return problem
  }

  func canBeReused() -> Bool {
    isReusable && check() == nil
  }

  func call(_ method: String, _ arguments: [String: Any]) async throws -> Any? {
    if let problem = check() { throw problem }
    guard let reader else { throw AutofillProblem.expired }
    let answer: Any?
    do {
      answer = try await reader.call(method, arguments)
    } catch {
      if let problem = check() { throw problem }
      let isGone = (error as? ReaderError)?.code == "NO_MATCH"
      throw isGone ? AutofillProblem.entryNotForSite : .failed
    }
    // It may have ended while Dart was working.
    if let problem = check() { throw problem }
    return answer
  }

  func end() {
    guard let reader else { return }
    self.reader = nil
    cancelTimer?()
    stopWatching?()
    reader.stop()
    let ended = users.values
    users.removeAll()
    ended.forEach { $0() }
  }

  fileprivate func attach(_ user: AnyObject, onEnd: @escaping () -> Void) {
    users[ObjectIdentifier(user)] = onEnd
  }

  /// Returns whether nobody uses it any more.
  fileprivate func detach(_ user: AnyObject) -> Bool {
    users.removeValue(forKey: ObjectIdentifier(user))
    return users.isEmpty
  }

  fileprivate var isUnused: Bool { users.isEmpty }

  fileprivate var hasEnded: Bool { reader == nil }
}

// MARK: - all requests of this process

/// Remembers the unlocked time from one request to the next. macOS keeps the
/// process between fills. If it ends, the next fill asks for Touch ID.
@MainActor
final class AutofillUnlock {
  fileprivate let environment: AutofillEnvironment
  private var current: UnlockedSession?
  private var sessions: [UnlockedSession] = []
  /// Counts sleep and screen lock, for an unlock that was running meanwhile.
  fileprivate private(set) var interruptions = 0

  init(_ environment: AutofillEnvironment) {
    self.environment = environment
  }

  /// The Mac went to sleep or its screen was locked.
  func interrupt() {
    interruptions += 1
    current = nil
    let ending = sessions
    sessions = []
    ending.forEach { $0.end() }
  }

  fileprivate func reusable() -> UnlockedSession? {
    guard let session = current else { return nil }
    guard session.canBeReused() else {
      current = nil
      endIfUnneeded(session)
      return nil
    }
    return session
  }

  fileprivate func adopt(_ session: UnlockedSession) {
    sessions.removeAll { $0.hasEnded }
    sessions.append(session)
    guard session.isReusable else { return }
    let previous = current
    current = session
    if let previous {
      endIfUnneeded(previous)
    }
  }

  fileprivate func endIfUnneeded(_ session: UnlockedSession) {
    if session !== current, session.isUnused {
      session.end()
      sessions.removeAll { $0 === session }
    }
  }

  /// Answers a request that may not show anything.
  ///
  /// There is no way from here to a Touch ID prompt. It throws when the user
  /// has to do something, and macOS then asks again with the sheet.
  func fillWithoutPrompt<Answer: FilledAnswer>(
    _ entry: EntryID, sites: [String], complete: (Answer) -> Void
  ) async throws {
    guard let session = reusable() else { throw AutofillProblem.expired }
    let user = NSObject()
    session.attach(user) {}
    defer {
      _ = session.detach(user)
      endIfUnneeded(session)
    }
    complete(try await session.answer(for: entry, sites: sites))
  }
}

extension UnlockedSession {
  /// With `sites`, only if the entry still belongs to one of them.
  fileprivate func answer<Answer: FilledAnswer>(
    for entry: EntryID, sites: [String]?
  ) async throws -> Answer {
    var arguments: [String: Any] = ["fileUuid": entry.file, "uuid": entry.entry]
    if let sites {
      arguments["identifiers"] = sites
    }
    return try Answer(await call(Answer.method, arguments))
  }
}

// MARK: - one request with a sheet

/// Everything one sheet may do. After `finish` it can do nothing any more.
@MainActor
final class AutofillRequest {
  private let unlock: AutofillUnlock
  private var session: UnlockedSession?
  private var presence: (any PresenceCheck)?
  private(set) var isFinished = false

  /// Whether Touch ID confirmed the user for this very request. Passwords and
  /// codes do not need it. Passkeys do, because the site is told that the user was
  /// verified: they must not rely on the unlocked time.
  private(set) var isUserVerified = false
  private var verifiedAt: Moment?

  /// The unlocked time ended while the sheet was open.
  var onSessionEnd: (() -> Void)?

  var unavailable: [String] { session?.unavailable ?? [] }

  var isUnlocked: Bool { session != nil }

  init(_ unlock: AutofillUnlock) {
    self.unlock = unlock
  }

  /// Ends the request, whether it was answered or cancelled. Closes a waiting
  /// Touch ID prompt, and nothing it was doing can unlock anything afterwards.
  func finish() {
    isFinished = true
    onSessionEnd = nil
    presence?.invalidate()
    presence = nil
    detach()
  }

  /// Asks for Touch ID. Without `forPasskey`, the unlocked time is enough.
  func unlockVaults(forPasskey: Bool = false, forCode: Bool = false) async throws {
    try stopIfFinished()
    guard presence == nil else { throw AutofillProblem.failed }
    isUserVerified = false
    detach()
    if !forPasskey, let session = unlock.reusable() {
      attach(session)
      return
    }
    try await openAfterTouchID(forPasskey ? .signIn : forCode ? .fillCode : .fillPassword)
  }

  /// With `codes`, only entries whose one-time code (TOTP) can be filled.
  func matches(for sites: [String], codes: Bool = false) async throws -> [EntryRow] {
    try await rows("matchEntries", ["identifiers": sites, "codes": codes])
  }

  func search(_ text: String, sites: [String], codes: Bool = false) async throws -> [EntryRow] {
    try await rows("searchEntries", ["query": text, "identifiers": sites, "codes": codes])
  }

  /// Hands over the password or code in the same step as the last check. Leave
  /// `sites` out only for an entry the user picked although it did not match.
  func fill<Answer: FilledAnswer>(
    _ entry: EntryID, sites: [String]?, complete: (Answer) -> Void
  ) async throws {
    guard let session else { throw AutofillProblem.expired }
    let answer: Answer = try await session.answer(for: entry, sites: sites)
    try stopIfFinished()
    if let problem = session.check() { throw problem }
    complete(answer)
  }

  func passkeys(for query: PasskeyQuery, search: String) async throws -> [EntryRow] {
    var arguments = query.arguments
    arguments["query"] = search
    return try await rows("matchPasskeys", arguments, arePasskeys: true)
  }

  /// Signs in, only after a Touch ID for this very request. Hands over the
  /// answer in the same step as the last check.
  func sign(
    _ query: PasskeyQuery, with entry: EntryID, complete: (SignedPasskey) -> Void
  ) async throws {
    // Not for as long as passwords may be filled, whatever the setting says.
    guard let session, isUserVerified, let verifiedAt,
      unlock.environment.now().includingSleep - verifiedAt.includingSleep
        < UnlockedSession.singleUse
    else { throw AutofillProblem.expired }
    var arguments = query.arguments
    arguments["fileUuid"] = entry.file
    arguments["uuid"] = entry.entry
    arguments["clientDataHash"] = query.clientDataHash
    let signed: SignedPasskey
    do {
      signed = try SignedPasskey(await session.call("signPasskey", arguments))
    } catch AutofillProblem.entryNotForSite {
      throw AutofillProblem.passkeyNotFound
    }
    try stopIfFinished()
    if let problem = session.check() { throw problem }
    guard isUserVerified else { throw AutofillProblem.expired }
    complete(signed)
  }

  private func rows(
    _ method: String, _ arguments: [String: Any], arePasskeys: Bool = false
  ) async throws -> [EntryRow] {
    guard let session else { throw AutofillProblem.expired }
    let answer = try await session.call(method, arguments)
    try stopIfFinished()
    guard let rows = answer as? [Any] else { throw AutofillProblem.failed }
    return rows.compactMap { EntryRow($0, isPasskey: arePasskeys) }
  }

  private func openAfterTouchID(_ reason: TouchIDReason) async throws {
    let environment = unlock.environment
    let before = try environment.files.state()
    let presence = environment.makePresence()
    guard !before.vaults.isEmpty else {
      // Without Touch ID the app cannot store a key, so it shares nothing.
      throw presence.obstacle() ?? (environment.files.isPrepared() ? .noDatabases : .notPrepared)
    }
    let interruptions = unlock.interruptions

    /// Asked again after every wait. The user may have closed the sheet, locked
    /// AuthPass or closed a database, and the Mac may have been locked.
    func stopIfChanged() throws {
      try stopIfFinished()
      guard interruptions == unlock.interruptions, !environment.isScreenLocked() else {
        throw AutofillProblem.expired
      }
      guard try environment.files.state() == before else { throw AutofillProblem.changed }
    }

    let reader = environment.makeReader()
    self.presence = presence
    defer {
      presence.invalidate()
      self.presence = nil
    }
    do {
      // Now, so that it is ready when the user has found the sensor.
      try reader.start()
      try await presence.verify(reason)
      let verifiedAt = environment.now()
      try stopIfChanged()

      let keys = try await presence.keys(for: before.vaults)
      try stopIfChanged()
      let vaults: [VaultToOpen] = try before.vaults.compactMap { vault in
        // Every save changes the fingerprint. An older key cannot open it.
        guard let key = keys[vault.keyId], key.kdfFingerprint == vault.kdfFingerprint else {
          return nil
        }
        return VaultToOpen(
          vault: vault, path: try environment.files.path(of: vault),
          transformedKey: key.transformedKey)
      }
      guard !vaults.isEmpty else { throw AutofillProblem.outdatedKeys }

      let answer = try await reader.open(vaults)
      try stopIfChanged()
      guard let results = answer as? [[String: Any]] else { throw AutofillProblem.failed }
      let opened = Set(
        results.filter { $0["status"] as? String == "open" }
          .compactMap { $0["fileUuid"] as? String })
      guard !opened.isEmpty else { throw AutofillProblem.outdatedKeys }

      let session = UnlockedSession(
        environment: environment, state: before, since: verifiedAt,
        reuse: environment.files.reuse(), reader: reader,
        unavailable: before.vaults.filter { !opened.contains($0.fileUuid) }.map(\.name))
      if let problem = session.check() { throw problem }
      isUserVerified = true
      self.verifiedAt = verifiedAt
      attach(session)
      unlock.adopt(session)
    } catch {
      reader.stop()
      try stopIfFinished()
      throw error as? AutofillProblem ?? .failed
    }
  }

  private func stopIfFinished() throws {
    if isFinished { throw AutofillProblem.cancelled }
  }

  private func attach(_ session: UnlockedSession) {
    self.session = session
    session.attach(self) { [weak self] in
      self?.session = nil
      self?.isUserVerified = false
      self?.onSessionEnd?()
    }
  }

  private func detach() {
    guard let session else { return }
    self.session = nil
    _ = session.detach(self)
    unlock.endIfUnneeded(session)
  }
}
