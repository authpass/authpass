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

  private let request: AutofillRequest
  private var purpose: Purpose
  private let onFill: (FilledCredential) -> Void
  private let onCancel: () -> Void
  /// Only the newest search or unlock may change what is shown.
  private var step = 0
  /// A second click on Unlock must not replace the one waiting for Touch ID.
  private var isStarting = false

  init(
    request: AutofillRequest, purpose: Purpose, requester: Requester,
    onFill: @escaping (FilledCredential) -> Void, onCancel: @escaping () -> Void
  ) {
    self.request = request
    self.purpose = purpose
    self.requester = requester
    self.onFill = onFill
    self.onCancel = onCancel
    request.onSessionEnd = { [weak self] in self?.sessionEnded() }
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
      try await request.unlockVaults()
      switch purpose {
      case .fill(let entry):
        try await fill(entry, sites: requester.sites)
      case .choose:
        try await load(step)
      }
    }
  }

  /// The suggestion did not work out. Offer the list instead.
  func showEntries() async {
    purpose = .choose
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
    if row.matchesSite {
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
    await run(step) { [self] in try await fill(row.id, sites: sites) }
  }

  private func fill(_ entry: EntryID, sites: [String]?) async throws {
    try await request.fill(entry, sites: sites) { credential in
      request.finish()
      onFill(credential)
    }
  }

  private func load(_ step: Int) async throws {
    let text = searchText.trimmingCharacters(in: .whitespaces)
    let sites = requester.sites
    // Not every app belongs to a website. Then the whole list is all we have.
    let found =
      text.isEmpty && !sites.isEmpty
      ? try await request.matches(for: sites)
      : try await request.search(text, sites: sites)
    guard step == self.step else { return }
    rows = found
    unavailable = request.unavailable
    content = .entries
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
    case .cancelled, .expired: return "AuthPass is locked"
    case .noDatabases: return "Open AuthPass to use AutoFill"
    case .outdatedKeys: return "Open your database in AuthPass"
    case .changed: return "Your databases have changed"
    case .touchIDMissing: return "AutoFill needs Touch ID"
    case .touchIDNotSetUp: return "Touch ID is not set up"
    case .touchIDLockedOut: return "Touch ID is locked"
    case .touchIDDisconnected: return "Touch ID is not connected"
    case .touchIDNotRecognized: return "Touch ID did not recognize you"
    case .entryNotForSite: return "This entry does not match"
    case .entryWithoutPassword: return "This entry has no password"
    case .failed: return "AuthPass could not fill"
    }
  }

  var message: String {
    switch self {
    case .cancelled, .expired:
      return "Use Touch ID to fill from your databases."
    case .noDatabases:
      return "No database is available. Open one in AuthPass, and check that AutoFill is on for it."
    case .outdatedKeys:
      return "It has to be opened there once before AutoFill can use it again."
    case .changed:
      return "AuthPass was locked, or a database was saved or closed. Unlock to continue."
    case .touchIDMissing:
      return "This Mac has no Touch ID, or it cannot be used right now. You can copy the password from AuthPass."
    case .touchIDNotSetUp:
      return "Add a fingerprint in System Settings › Touch ID & Password, then open your database in AuthPass again."
    case .touchIDLockedOut:
      return "Lock your Mac and unlock it with your password. Then try again."
    case .touchIDDisconnected:
      return "Connect your keyboard with Touch ID, or open your Mac, and try again."
    case .touchIDNotRecognized:
      return "Try again."
    case .entryNotForSite:
      return "It was removed, or its website changed. Choose another entry from the list."
    case .entryWithoutPassword:
      return "Add one in AuthPass, or choose another entry."
    case .failed:
      return "Something went wrong. Try again, or copy the password from AuthPass."
    }
  }

  var action: Action {
    switch self {
    case .cancelled, .expired, .changed, .touchIDLockedOut, .touchIDDisconnected,
      .touchIDNotRecognized, .failed:
      return .unlock
    case .entryNotForSite, .entryWithoutPassword:
      return .showEntries
    case .noDatabases, .outdatedKeys, .touchIDMissing:
      return .openAuthPass
    case .touchIDNotSetUp:
      return .none
    }
  }
}
