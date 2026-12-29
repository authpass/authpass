import Foundation

// Creating a passkey. Only the app writes to a database, so the extension asks
// the user, checks Touch ID and has the app save it. Plain Swift without a
// socket or Touch ID, so test/autofill/NewPasskeyTests.swift can run it.

/// What a website or app asks for. macOS has checked that it may use this site.
struct NewPasskey: Equatable {
  /// ES256, the only kind AuthPass creates.
  static let algorithm = -7

  /// The `rpId`.
  let site: String
  let account: String
  let userHandle: Data
  let clientDataHash: Data
  /// COSE numbers of the kinds the website accepts.
  let algorithms: [Int]
  /// Credential ids the website already knows.
  let excluded: [Data]
}

struct OpenVault: Identifiable, Hashable {
  let id: String
  let name: String
}

/// What the app has open right now.
struct OpenVaults: Equatable {
  /// Whether any database is open, also one which cannot take a passkey.
  let isOpen: Bool
  let vaults: [OpenVault]
  /// Several may be open, even if only one can take a passkey right now.
  var hasToAsk = false

  static let none = OpenVaults(isOpen: false, vaults: [])

  static func decode(_ answer: [String: Any]) throws -> OpenVaults {
    guard let isOpen = answer["isOpen"] as? Bool, let rows = answer["vaults"] as? [[String: Any]]
    else { throw AutofillProblem.failed }
    let vaults = try rows.map { row in
      guard let id = row["id"] as? String, let name = row["name"] as? String else {
        throw AutofillProblem.failed
      }
      return OpenVault(id: id, name: name)
    }
    // Older apps only listed writable vaults. Ask unless the app explicitly
    // says there is no other choice, even among vaults with pending edits.
    let choose = answer["choose"] as? NSNumber
    let canSkip = choose.map { CFGetTypeID($0) == CFBooleanGetTypeID() && !$0.boolValue } ?? false
    return OpenVaults(isOpen: isOpen, vaults: vaults, hasToAsk: !canSkip)
  }
}

struct CreatedPasskey: Equatable {
  let credentialID: Data
  let attestationObject: Data
}

enum NewPasskeyAnswer: Equatable {
  /// Saved in the database.
  case created(CreatedPasskey)
  /// The database has one of the `excluded` passkeys.
  case registered
  case exists
  case failed
}

/// Something answers, but it is not our app, or the secret shared with it is
/// missing. Returning to AuthPass usually repairs that.
struct AppNotVerified: Error {}

/// The AuthPass app.
@MainActor
protocol PasskeySaver: AnyObject {
  /// `OpenVaults.none` if the app does not run or does not answer. Throws
  /// `AppNotVerified`, or an `AutofillProblem` if waiting cannot help.
  func vaults() async throws -> OpenVaults
  func create(_ passkey: NewPasskey, in vault: OpenVault) async throws -> NewPasskeyAnswer
}

@MainActor
final class NewPasskeyModel: ObservableObject {
  enum Content: Equatable {
    case working
    /// The user has to do something in AuthPass. Continues by itself.
    case waiting(isOpen: Bool)
    case form
    case saving
    case problem(AutofillProblem)
  }

  @Published private(set) var content = Content.working
  @Published private(set) var vaults: [OpenVault] = []
  @Published var vault: OpenVault?

  let passkey: NewPasskey

  /// About half a minute, enough to open AuthPass.
  static let patience = 30

  private let app: any PasskeySaver
  private let makePresence: () -> (any PresenceCheck)?
  private let isScreenLocked: () -> Bool
  private let pause: () async -> Void
  private let onCreate: (CreatedPasskey) -> Void
  private let onRegistered: () -> Void
  private let onCancel: () -> Void

  private var presence: (any PresenceCheck)?
  private var isBusy = false
  private(set) var isFinished = false

  init(
    passkey: NewPasskey, app: any PasskeySaver,
    makePresence: @escaping () -> (any PresenceCheck)?,
    isScreenLocked: @escaping () -> Bool,
    pause: @escaping () async -> Void,
    onCreate: @escaping (CreatedPasskey) -> Void,
    onRegistered: @escaping () -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.passkey = passkey
    self.app = app
    self.makePresence = makePresence
    self.isScreenLocked = isScreenLocked
    self.pause = pause
    self.onCreate = onCreate
    self.onRegistered = onRegistered
    self.onCancel = onCancel
  }

  /// Waits until a database can take the passkey.
  func start() async {
    var hasToShowForm = false
    await run { [self] in
      content = .working
      guard passkey.algorithms.contains(NewPasskey.algorithm) else {
        throw AutofillProblem.passkeyNotAccepted
      }
      guard let check = makePresence() else { throw AutofillProblem.failed }
      let obstacle = check.obstacle()
      check.invalidate()
      if let obstacle { throw obstacle }

      var refusals = 0
      while true {
        let open: OpenVaults
        do {
          open = try await app.vaults()
          refusals = 0
        } catch is AppNotVerified {
          refusals += 1
          guard refusals < Self.patience else { throw AutofillProblem.passkeyFailed }
          open = .none
        }
        if isFinished { return }
        if !open.vaults.isEmpty {
          vaults = open.vaults
          if open.hasToAsk { hasToShowForm = true }
          vault = vaults.first { $0.id == vault?.id } ?? vaults[0]
          content = .form
          return
        }
        content = .waiting(isOpen: open.isOpen)
        hasToShowForm = true
        await pause()
        if isFinished { return }
      }
    }
    // Nothing to choose, and the user has just chosen AuthPass. After a wait
    // the user may still be in the other window, so do not surprise them. If
    // another database is open too, this one may not be the one they expect.
    // AutoFill rule: passkey-vault (docs/autofill/rules.md)
    if content == .form, vaults.count == 1, !hasToShowForm {
      await create()
    }
  }

  /// Asks for Touch ID and saves the passkey.
  func create() async {
    guard content == .form, let vault else { return }
    await run { [self] in
      guard let check = makePresence() else { throw AutofillProblem.failed }
      presence = check
      content = .working
      defer {
        check.invalidate()
        presence = nil
      }
      do {
        try await check.verify(.createPasskey)
      } catch AutofillProblem.cancelled {
        // Back to the button, unless the window is closed.
        content = .form
        return
      }
      if isFinished { return }
      guard !isScreenLocked() else {
        content = .form
        return
      }
      content = .saving
      let answer = try await app.create(passkey, in: vault)
      // Closed while saving. The passkey stays in the database, and the app
      // returns the same one if the user soon tries again.
      if isFinished { return }
      switch answer {
      case .created(let created):
        finish()
        onCreate(created)
      case .registered:
        finish()
        onRegistered()
      case .exists:
        throw AutofillProblem.passkeyExists
      case .failed:
        throw AutofillProblem.passkeyNotSaved
      }
    }
  }

  func cancel() {
    finish()
    onCancel()
  }

  /// The window is gone. Closes a waiting Touch ID prompt, and nothing is sent
  /// or answered afterwards.
  func finish() {
    isFinished = true
    presence?.invalidate()
  }

  private func run(_ action: () async throws -> Void) async {
    guard !isBusy, !isFinished else { return }
    isBusy = true
    defer { isBusy = false }
    do {
      try await action()
    } catch {
      guard !isFinished else { return }
      switch error as? AutofillProblem ?? .failed {
      case .touchIDMissing: content = .problem(.cannotCreateWithoutTouchID)
      case .failed: content = .problem(.passkeyFailed)
      case let problem: content = .problem(problem)
      }
    }
  }
}
