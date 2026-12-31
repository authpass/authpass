import Foundation

/// What the sheet shows and what its buttons do. The views are in
/// AutofillSheet.swift.
@MainActor
final class AutofillSheetModel: ObservableObject {
  enum Content: Equatable {
    case working
    case entries
    case problem(AutofillProblem)
  }

  enum Purpose {
    /// The user opened the list.
    case choose
    /// The user clicked a suggestion.
    case fill(EntryID)
  }

  @Published private(set) var content = Content.working
  @Published private(set) var rows: [EntryRow] = []
  @Published private(set) var unavailable: [String] = []
  @Published var searchText = ""
  /// An entry of another site, until the user confirms it.
  @Published var unconfirmed: EntryRow?

  let requester: Requester
  /// Set if a passkey can answer. Then every sheet starts with Touch ID.
  let passkey: PasskeyQuery?
  /// Set if the field is for a one-time code (TOTP). Then only entries with a
  /// code are shown, and nothing else is ever filled.
  private let onFillCode: ((FilledCode) -> Void)?
  var isForCode: Bool { onFillCode != nil }
  /// User name of the clicked suggestion. Nil once the list is shown instead.
  private(set) var account: String?

  private let request: AutofillRequest
  private var purpose: Purpose
  private let onFill: (FilledCredential) -> Void
  private let onSign: (SignedPasskey) -> Void
  private let onCancel: () -> Void
  /// Only the newest search or unlock may change what is shown.
  private var step = 0
  /// A second click on Unlock must not replace the one waiting for Touch ID.
  private var isStarting = false

  init(
    request: AutofillRequest, purpose: Purpose, requester: Requester,
    passkey: PasskeyQuery? = nil, account: String? = nil,
    onFill: @escaping (FilledCredential) -> Void,
    onFillCode: ((FilledCode) -> Void)? = nil,
    onSign: @escaping (SignedPasskey) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.request = request
    self.purpose = purpose
    self.requester = requester
    self.passkey = passkey
    self.account = account
    self.onFill = onFill
    self.onFillCode = onFillCode
    self.onSign = onSign
    self.onCancel = onCancel
    request.onSessionEnd = { [weak self] in self?.sessionEnded() }
  }

  var title: String {
    if let passkey {
      return autofillText("SignInTo", ["site": passkey.site])
    }
    if isForCode {
      return requester.name.map { autofillText("CodesFor", ["site": $0]) }
        ?? autofillText("Codes")
    }
    return requester.name.map { autofillText("PasswordsFor", ["site": $0]) }
      ?? autofillText("Passwords")
  }

  func start() async {
    guard !isStarting else { return }
    isStarting = true
    defer { isStarting = false }
    let step = nextStep()
    rows = []
    unconfirmed = nil
    content = .working
    await run(step) { [self] in
      if case .fill = purpose, passkey != nil {
        try await namingPasskey { try await request.unlockVaults(forPasskey: true) }
      } else {
        try await request.unlockVaults(forPasskey: passkey != nil, forCode: isForCode)
      }
      switch purpose {
      case .fill(let entry):
        if let passkey {
          try await sign(passkey, with: entry)
        } else {
          try await fill(entry, sites: requester.sites)
        }
      case .choose:
        try await load(step)
      }
    }
  }

  /// The suggestion did not work out. Offer the list instead.
  func showEntries() async {
    purpose = .choose
    account = nil
    // The Touch ID of this sheet still counts, even with "ask every time".
    guard request.isUnlocked else {
      await start()
      return
    }
    let step = nextStep()
    content = .working
    await run(step) { [self] in try await load(step) }
  }

  func search() async {
    guard content == .entries else { return }
    let step = nextStep()
    await run(step) { [self] in try await load(step) }
  }

  func pick(_ row: EntryRow) async {
    guard content == .entries else { return }
    if row.id.isPasskey {
      guard let query = passkey, let credentialID = row.credentialID else { return }
      let passkey = PasskeyQuery(
        site: query.site, clientDataHash: query.clientDataHash, allowed: [credentialID])
      let step = nextStep()
      await run(step) { [self] in try await sign(passkey, with: row.id.entry) }
    } else if row.matchesSite {
      await fillPicked(row, sites: requester.sites)
    } else if requester.name == nil {
      // There is nothing to compare with or to ask about.
      await fillPicked(row, sites: nil)
    } else {
      unconfirmed = row
    }
  }

  func confirm(_ row: EntryRow) async {
    unconfirmed = nil
    guard content == .entries else { return }
    await fillPicked(row, sites: nil)
  }

  func cancel() {
    step += 1
    request.finish()
    onCancel()
  }

  private func fillPicked(_ row: EntryRow, sites: [String]?) async {
    let step = nextStep()
    await run(step) { [self] in try await fill(row.id.entry, sites: sites) }
  }

  private func fill(_ entry: EntryID, sites: [String]?) async throws {
    // AutoFill rule: code-fields
    if let onFillCode {
      try await request.fill(entry, sites: sites) { (code: FilledCode) in
        request.finish()
        onFillCode(code)
      }
    } else {
      try await request.fill(entry, sites: sites) { (credential: FilledCredential) in
        request.finish()
        onFill(credential)
      }
    }
  }

  private func sign(_ passkey: PasskeyQuery, with entry: EntryID) async throws {
    try await namingPasskey {
      try await request.sign(passkey, with: entry) { signed in
        request.finish()
        onSign(signed)
      }
    }
  }

  /// The window can also offer passwords, so only some steps are about a passkey.
  private func namingPasskey(_ action: () async throws -> Void) async throws {
    do {
      try await action()
    } catch {
      let problem = error as? AutofillProblem ?? .failed
      throw problem == .failed ? .passkeyFailed : problem
    }
  }

  private func load(_ step: Int) async throws {
    let text = searchText.trimmingCharacters(in: .whitespaces)
    let sites = requester.sites
    // Not every app belongs to a website. Then the whole list is all we have.
    let found =
      text.isEmpty && !sites.isEmpty
      ? try await request.matches(for: sites, codes: isForCode)
      : try await request.search(text, sites: sites, codes: isForCode)
    let passkeys = try await matchingPasskeys(text)
    guard step == self.step else { return }
    rows = passkeys + found
    unavailable = request.unavailable
    content = .entries
  }

  /// Only those of the site. A passkey can never sign in anywhere else.
  private func matchingPasskeys(_ text: String) async throws -> [EntryRow] {
    guard let passkey else { return [] }
    return try await request.passkeys(for: passkey, search: text)
  }

  private func run(_ step: Int, _ action: () async throws -> Void) async {
    do {
      try await action()
    } catch {
      guard step == self.step, !request.isFinished else { return }
      show(error as? AutofillProblem ?? .failed)
    }
  }

  private func sessionEnded() {
    guard content == .entries else { return }
    step += 1
    show(.expired)
  }

  private func show(_ problem: AutofillProblem) {
    rows = []
    unavailable = []
    unconfirmed = nil
    searchText = ""
    content = .problem(problem)
  }

  private func nextStep() -> Int {
    step += 1
    return step
  }
}

extension AutofillProblem {
  enum Action: Equatable {
    case unlock
    case showEntries
    case openAuthPass
    case none
  }

  var title: String {
    switch self {
    case .cancelled, .expired: return autofillText("LockedTitle")
    case .notPrepared: return autofillText("NotPreparedTitle")
    case .noDatabases: return autofillText("NoDatabasesTitle")
    case .outdatedKeys: return autofillText("OutdatedKeysTitle")
    case .changed: return autofillText("ChangedTitle")
    case .touchIDMissing: return autofillText("TouchIdMissingTitle")
    case .touchIDNotSetUp: return autofillText("TouchIdNotSetUpTitle")
    case .touchIDLockedOut: return autofillText("TouchIdLockedTitle")
    case .touchIDDisconnected: return autofillText("TouchIdDisconnectedTitle")
    case .touchIDNotRecognized: return autofillText("TouchIdNotRecognizedTitle")
    case .entryNotForSite: return autofillText("EntryNotForSiteTitle")
    case .entryWithoutPassword: return autofillText("EntryWithoutPasswordTitle")
    case .passkeyNotFound: return autofillText("PasskeyNotFoundTitle")
    case .cannotCreatePasskeys: return autofillText("CannotCreatePasskeysTitle")
    case .cannotCreateWithoutTouchID: return autofillText("TouchIdMissingTitle")
    case .passkeyNotAccepted: return autofillText("PasskeyNotAcceptedTitle")
    case .passkeyExists: return autofillText("PasskeyExistsTitle")
    case .passkeyNotSaved: return autofillText("PasskeyNotSavedTitle")
    case .passkeyFailed: return autofillText("PasskeyFailedTitle")
    case .failed: return autofillText("FailedTitle")
    }
  }

  var message: String {
    switch self {
    case .cancelled, .expired: return autofillText("Locked")
    case .notPrepared: return autofillText("NotPrepared")
    case .noDatabases: return autofillText("NoDatabases")
    case .outdatedKeys: return autofillText("OutdatedKeys")
    case .changed: return autofillText("Changed")
    case .touchIDMissing: return autofillText("TouchIdMissing")
    case .touchIDNotSetUp: return autofillText("TouchIdNotSetUp")
    case .touchIDLockedOut: return autofillText("TouchIdLocked")
    case .touchIDDisconnected: return autofillText("TouchIdDisconnected")
    case .touchIDNotRecognized: return autofillText("TouchIdNotRecognized")
    case .entryNotForSite: return autofillText("EntryNotForSite")
    case .entryWithoutPassword: return autofillText("EntryWithoutPassword")
    case .passkeyNotFound: return autofillText("PasskeyNotFound")
    case .cannotCreatePasskeys: return autofillText("CannotCreatePasskeys")
    case .cannotCreateWithoutTouchID: return autofillText("CannotCreateWithoutTouchId")
    case .passkeyNotAccepted: return autofillText("PasskeyNotAccepted")
    case .passkeyExists: return autofillText("PasskeyExists")
    case .passkeyNotSaved: return autofillText("PasskeyNotSaved")
    case .passkeyFailed: return autofillText("PasskeyFailed")
    case .failed: return autofillText("Failed")
    }
  }

  var action: Action {
    switch self {
    case .cancelled, .expired, .changed, .touchIDLockedOut, .touchIDDisconnected,
      .touchIDNotRecognized, .passkeyExists, .passkeyNotSaved, .passkeyFailed,
      .failed:
      return .unlock
    case .entryNotForSite, .entryWithoutPassword:
      return .showEntries
    case .notPrepared, .noDatabases, .outdatedKeys, .touchIDMissing:
      return .openAuthPass
    case .touchIDNotSetUp, .passkeyNotFound, .cannotCreatePasskeys, .cannotCreateWithoutTouchID,
      .passkeyNotAccepted:
      return .none
    }
  }
}
