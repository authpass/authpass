import AuthenticationServices
import Flutter
import UIKit
import os

/// A website or app asking for a passkey. The system has checked who is asking.
struct PasskeyQuery {
  /// The `rpId`.
  let site: String
  let clientDataHash: Data
  /// The credential ids the site accepts. Empty if it accepts any.
  let allowed: [Data]
  /// The suggestion the user tapped. Only this one may answer then.
  let suggestion: Entry?

  struct Entry {
    let fileUuid: String
    let uuid: String

    /// Reads what `AutofillIdentities.recordIdentifier` wrote.
    init?(recordIdentifier: String?) {
      guard
        let parts = recordIdentifier?.split(
          separator: ":", maxSplits: 1, omittingEmptySubsequences: false),
        parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty
      else { return nil }
      fileUuid = String(parts[0])
      uuid = String(parts[1])
    }
  }

  fileprivate func arguments(allowed: [Data]) -> [String: Any] {
    ["rpId": site, "allowed": allowed.map { FlutterStandardTypedData(bytes: $0) }]
  }
}

/// The picker the system shows when the user taps AuthPass in the QuickType
/// bar or the password menu.
///
/// Everything expensive happens in Dart: this opens the mirrored vaults, asks
/// for the entries matching the requested service, and shows them. No password
/// is fetched until a row is tapped — the list only ever holds titles and
/// usernames.
final class CredentialListViewController: UITableViewController {
  /// How long one Face ID may answer for a passkey. The answer tells the site
  /// that the user was verified, so a list left open must ask again.
  private static let verificationLasts = Duration.seconds(60)

  private let attempt: AutofillOutcomes.Attempt
  private let engine: AutofillEngine
  private let serviceIdentifiers: [ASCredentialServiceIdentifier]
  private let passkey: PasskeyQuery?
  private let onPick: (ASPasswordCredential) -> Void
  private let onSign: (ASPasskeyAssertionCredential) -> Void
  private let onCancel: () -> Void

  /// Passkeys first, then passwords.
  private var matches: [Match] = []
  private var message: String?
  /// Whether tapping the message asks for Face ID again.
  private var canRetry = false
  /// The clock also counts while the device sleeps.
  private var verifiedAt: ContinuousClock.Instant?
  /// Cancelled or answered. Nothing may happen after that.
  private var isFinished = false
  private var work: Task<Void, Never>?
  /// The screen can appear more than once.
  private var hasStarted = false
  /// A second tap must not answer the same request again.
  private var isAnswering = false
  /// New passkeys which the app has not added to a vault yet.
  private var waiting = 0

  private let logger = Logger(
    subsystem: "design.codeux.authpass", category: "autofill")

  init(
    attempt: AutofillOutcomes.Attempt,
    engine: AutofillEngine,
    serviceIdentifiers: [ASCredentialServiceIdentifier],
    passkey: PasskeyQuery?,
    onPick: @escaping (ASPasswordCredential) -> Void,
    onSign: @escaping (ASPasskeyAssertionCredential) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.attempt = attempt
    self.engine = engine
    self.serviceIdentifiers = serviceIdentifiers
    self.passkey = passkey
    self.onPick = onPick
    self.onSign = onSign
    self.onCancel = onCancel
    super.init(style: .insetGrouped)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "AuthPass"
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "credential")
  }

  /// Not earlier: iOS can refuse Face ID while this screen is not visible yet.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !hasStarted else { return }
    hasStarted = true
    isAnswering = true
    work = Task {
      defer { isAnswering = false }
      await load()
    }
  }

  @objc private func cancelTapped() {
    guard !isFinished else { return }
    isFinished = true
    work?.cancel()
    onCancel()
  }

  // MARK: - loading

  private func load() async {
    do {
      guard try await unlock() else {
        return showNothingEnabled()
      }

      if let passkey, let suggestion = passkey.suggestion {
        return try await sign(
          passkey, fileUuid: suggestion.fileUuid, uuid: suggestion.uuid,
          allowed: passkey.allowed)
      }

      var found: [Match] = []
      if let passkey {
        let result = try await engine.invoke(
          "matchPasskeys", passkey.arguments(allowed: passkey.allowed))
        found += (result as? [[String: Any]] ?? []).compactMap(Match.init)
      }
      let identifiers = serviceIdentifiers.map { $0.identifier }
      let result = try await engine.invoke(
        "matchEntries", ["identifiers": identifiers])
      found += (result as? [[String: Any]] ?? []).compactMap(Match.init)
      matches = found

      if matches.isEmpty {
        attempt.finish(.noMatch)
        let what = passkey?.site ?? identifiers.first ?? "this app"
        return show(message: "No entries for \(what).")
      }
      message = nil
      tableView.reloadData()
    } catch {
      show(error)
    }
  }

  /// Asks for Face ID and opens the vaults. False if there is none to open.
  private func unlock() async throws -> Bool {
    verifiedAt = nil
    let reason =
      passkey.map { "Sign in to \($0.site)" } ?? "Unlock AuthPass to fill a password"
    return try await AutofillVaultStore.withVaults(reason: reason) { vaults in
      // Called again if the app saved meanwhile, with the same Face ID.
      if verifiedAt == nil {
        verifiedAt = .now
      }
      try engine.start()
      let opened = try await engine.invoke(
        "openVaults", ["vaults": vaults.map { $0.channelArguments }])
      waiting = (opened as? [[String: Any]] ?? []).reduce(0) {
        $0 + ($1["waiting"] as? Int ?? 0)
      }
    }
  }

  private func showNothingEnabled() {
    attempt.finish(.unavailable)
    // Either nothing is enabled for autofill, or every cached key went stale.
    // Both are fixed in the app, not here.
    show(message: "Open AuthPass and enable AutoFill for a vault.")
  }

  private func show(_ error: Error) {
    guard !isFinished else { return }
    switch error {
    case AutofillVaultStore.StoreError.cancelled:
      attempt.finish(.cancelled)
      // Not a failure. The user declined Face ID, and telling them something
      // went wrong when they chose this would be both wrong and alarming.
      show(
        message: passkey?.suggestion == nil
          ? "Unlock AuthPass to see your entries." : "Unlock AuthPass to use your passkey.",
        canRetry: true)
    case let AutofillVaultStore.StoreError.notRecognized(biometry):
      attempt.finish(.cancelled)
      show(message: "\(biometry) did not recognize you. Tap to try again.", canRetry: true)
    case let error as AutofillVaultStore.StoreError where error.explanation != nil:
      attempt.finish(.unavailable)
      show(message: error.explanation!)
    case AutofillEngineError.dart(code: "NO_MATCH", _), AutofillEngineError.dart(code: "NOT_OPEN", _):
      attempt.finish(.noMatch)
      // Suggestions can be older than the vault.
      show(message: "This passkey is not in your vaults any more. "
        + "Open AuthPass to update the suggestions.")
    default:
      attempt.finish(.failed)
      // Only the kind of error: a message could name a vault.
      let kind = error as NSError
      logger.error(
        "AutoFill lookup failed: \(kind.domain, privacy: .public) \(kind.code, privacy: .public)")
      show(message: "AuthPass could not read your vaults. Tap to try again.", canRetry: true)
    }
  }

  private func show(message: String, canRetry: Bool = false) {
    self.message = message
    self.canRetry = canRetry
    matches = []
    tableView.reloadData()
  }

  // MARK: - passkeys

  /// Signs in, only with a Face ID for this request that is still fresh.
  private func sign(
    _ passkey: PasskeyQuery, fileUuid: String, uuid: String, allowed: [Data]
  ) async throws {
    if !isVerified {
      guard try await unlock() else {
        return showNothingEnabled()
      }
    }
    var arguments = passkey.arguments(allowed: allowed)
    arguments["fileUuid"] = fileUuid
    arguments["uuid"] = uuid
    arguments["clientDataHash"] = FlutterStandardTypedData(bytes: passkey.clientDataHash)
    guard let signed = try await engine.invoke("signPasskey", arguments) as? [String: Any],
      let credentialID = signed["credentialId"] as? FlutterStandardTypedData,
      let userHandle = signed["userHandle"] as? FlutterStandardTypedData,
      let authenticatorData = signed["authenticatorData"] as? FlutterStandardTypedData,
      let signature = signed["signature"] as? FlutterStandardTypedData
    else {
      throw AutofillEngineError.dart(code: "FAILED", message: "no signature")
    }
    guard !isFinished else { return }
    isFinished = true
    onSign(
      ASPasskeyAssertionCredential(
        userHandle: userHandle.data, relyingParty: passkey.site, signature: signature.data,
        clientDataHash: passkey.clientDataHash, authenticatorData: authenticatorData.data,
        credentialID: credentialID.data))
  }

  private var isVerified: Bool {
    verifiedAt.map { $0.duration(to: .now) < Self.verificationLasts } ?? false
  }

  // MARK: - table

  override func numberOfSections(in tableView: UITableView) -> Int { 1 }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    message != nil ? 1 : matches.count
  }

  /// Until the app is opened, a new passkey exists only on this device.
  override func tableView(
    _ tableView: UITableView, titleForFooterInSection section: Int
  ) -> String? {
    switch waiting {
    case 0: nil
    case 1: "A new passkey is not in your vault yet. Open AuthPass to add it."
    default: "\(waiting) new passkeys are not in your vaults yet. Open AuthPass to add them."
    }
  }

  override func tableView(
    _ tableView: UITableView, cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "credential", for: indexPath)
    var content = cell.defaultContentConfiguration()
    if let message = message {
      content.text = message
      content.textProperties.color = canRetry ? .tintColor : .secondaryLabel
      cell.selectionStyle = canRetry ? .default : .none
    } else {
      let match = matches[indexPath.row]
      content.text = match.label
      // The vault name earns its place when several are open: two entries can
      // look identical otherwise. So does "Passkey", for an entry with both.
      content.secondaryText = [
        match.credentialID == nil ? nil : "Passkey", match.username, match.fileName,
      ]
      .compactMap { $0?.isEmpty == false ? $0 : nil }
      .joined(separator: " — ")
      cell.selectionStyle = .default
    }
    cell.contentConfiguration = content
    return cell
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard !isAnswering else { return }
    if message != nil {
      guard canRetry else { return }
      isAnswering = true
      work = Task {
        defer { isAnswering = false }
        await load()
      }
      return
    }
    guard indexPath.row < matches.count else { return }
    let match = matches[indexPath.row]
    isAnswering = true
    work = Task {
      defer { isAnswering = false }
      if let credentialID = match.credentialID {
        await pickPasskey(match, credentialID)
      } else {
        await pickPassword(match)
      }
    }
  }

  private func pickPasskey(_ match: Match, _ credentialID: Data) async {
    guard let passkey else { return }
    do {
      // Only the passkey of this row, also if its entry changed meanwhile.
      try await sign(
        passkey, fileUuid: match.fileUuid, uuid: match.uuid, allowed: [credentialID])
    } catch AutofillVaultStore.StoreError.cancelled {
      // The list is still there, for another try.
    } catch {
      show(error)
    }
  }

  private func pickPassword(_ match: Match) async {
    do {
      let result = try await engine.invoke(
        "credentialFor", ["fileUuid": match.fileUuid, "uuid": match.uuid])
      guard let credential = result as? [String: Any],
        let password = credential["password"] as? String
      else {
        throw AutofillEngineError.dart(code: "FAILED", message: "no credential")
      }
      guard !isFinished else { return }
      isFinished = true
      onPick(
        ASPasswordCredential(
          user: credential["username"] as? String ?? "",
          password: password))
    } catch {
      guard !isFinished else { return }
      attempt.finish(.failed)
      logger.error("AutoFill could not read entry")
      show(message: "AuthPass could not read that entry.")
    }
  }

  /// One row: metadata only, which is all that crosses the channel until the
  /// user picks.
  struct Match {
    let fileUuid: String
    let fileName: String?
    let uuid: String
    let label: String?
    let username: String?
    /// Set if this row is a passkey.
    let credentialID: Data?

    init?(_ json: [String: Any]) {
      guard let fileUuid = json["fileUuid"] as? String,
        let uuid = json["uuid"] as? String
      else { return nil }
      self.fileUuid = fileUuid
      self.uuid = uuid
      self.fileName = json["fileName"] as? String
      self.label = json["label"] as? String
      self.username = json["username"] as? String
      self.credentialID = (json["credentialId"] as? FlutterStandardTypedData)?.data
    }
  }
}

extension AutofillVaultStore.StoreError {
  /// What to tell the user, for the problems every screen can have. Nil for
  /// those a screen explains itself.
  @MainActor
  var explanation: String? {
    switch self {
    case .notRecognized(let biometry):
      return "\(biometry) did not recognize you. Try again."
    case .biometryLockout(let biometry):
      // Recoverable, and the recovery is somewhere this extension cannot reach,
      // so say where it is rather than describing the symptom. Both nouns come
      // from the device: this runs on Touch ID iPhones and on iPads.
      let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
      return "\(biometry) is locked. Unlock your \(device) with your passcode once, "
        + "then try again."
    case .biometryNotEnrolled:
      return "AutoFill needs Face ID or Touch ID, which is not set up on this device."
    case .mirrorChanging:
      return "AuthPass is updating your vaults. Try again."
    case .noContainer, .noVaults, .cancelled, .notStored:
      return nil
    }
  }
}
