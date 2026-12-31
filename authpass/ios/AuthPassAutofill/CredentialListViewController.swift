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

/// A field asking for a one-time code (TOTP).
struct CodeQuery {
  /// The suggestion the user tapped. Only the code of this entry is filled then.
  let suggestion: PasskeyQuery.Entry?
  let onFill: (String) -> Void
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
  /// Set if the field is for a code. Then nothing else is shown or filled.
  private let code: CodeQuery?
  private let onPick: (ASPasswordCredential) -> Void
  private let onSign: (ASPasskeyAssertionCredential) -> Void
  private let onCancel: () -> Void

  /// Passkeys and passwords, each with a title above them.
  private var sections: [(title: String, matches: [Match])] = []
  private var message: String?
  /// The button below the message, which asks for Face ID again.
  private var retry: String?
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
    code: CodeQuery?,
    onPick: @escaping (ASPasswordCredential) -> Void,
    onSign: @escaping (ASPasskeyAssertionCredential) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.attempt = attempt
    self.engine = engine
    self.serviceIdentifiers = serviceIdentifiers
    self.passkey = passkey
    self.code = code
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
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "credential")
    tableView.backgroundColor = AutofillColors.surface
    tableView.cellLayoutMarginsFollowReadableWidth = true
    tableView.tableHeaderView =
      site.map {
        AutofillHeader(keyHeight: 44, caption: autofillText("SignInTo"), title: $0)
      } ?? AutofillHeader(
        keyHeight: 44, caption: autofillText("AutoFill"), title: autofillText("ChooseLogin"))
  }

  /// Who asks. The system has checked it.
  private var site: String? {
    passkey?.site ?? serviceIdentifiers.first.map { displaySite($0.identifier) }
  }

  /// A table does not do this for its header.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    guard let header = tableView.tableHeaderView else { return }
    let height = header.systemLayoutSizeFitting(
      CGSize(width: tableView.bounds.width, height: 0),
      withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
    ).height
    if header.frame.height != height || header.frame.width != tableView.bounds.width {
      header.frame.size = CGSize(width: tableView.bounds.width, height: height)
      tableView.tableHeaderView = header
    }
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
      if let code, let suggestion = code.suggestion {
        return try await fill(code, fileUuid: suggestion.fileUuid, uuid: suggestion.uuid)
      }

      var found: [Match] = []
      if let passkey {
        let result = try await engine.invoke(
          "matchPasskeys", passkey.arguments(allowed: passkey.allowed))
        found += (result as? [[String: Any]] ?? []).compactMap(Match.init)
      }
      let result = try await engine.invoke(
        "matchEntries", ["identifiers": identifiers, "codes": code != nil])
      found += (result as? [[String: Any]] ?? []).compactMap(Match.init)

      if found.isEmpty {
        attempt.finish(.noMatch)
        return show(
          message: code == nil ? autofillText("NoMatch") : autofillText("NoCodeMatch"))
      }
      message = nil
      sections = [
        (autofillText("Passkeys"), found.filter { $0.credentialID != nil }),
        (
          code == nil ? autofillText("Passwords") : autofillText("Codes"),
          found.filter { $0.credentialID == nil }
        ),
      ].filter { !$0.1.isEmpty }
      tableView.reloadData()
    } catch {
      show(error)
    }
  }

  /// Asks for Face ID and opens the vaults. False if there is none to open.
  private func unlock() async throws -> Bool {
    verifiedAt = nil
    let reason =
      passkey.map { autofillText("FaceIdSignInReason", ["site": $0.site]) }
      ?? (code == nil ? autofillText("FaceIdFillReason") : autofillText("FaceIdCodeReason"))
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
    show(message: autofillText("NoVaults"))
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
          ? autofillText("LockedEntries") : autofillText("LockedPasskey"),
        retry: autofillText("Unlock"))
    case let AutofillVaultStore.StoreError.notRecognized(biometry):
      attempt.finish(.cancelled)
      show(
        message: autofillText("NotRecognized", ["biometry": biometry]),
        retry: autofillText("TryAgain"))
    case let error as AutofillVaultStore.StoreError where error.explanation != nil:
      attempt.finish(.unavailable)
      show(message: error.explanation!)
    case AutofillEngineError.dart(code: "NO_MATCH", _), AutofillEngineError.dart(code: "NOT_OPEN", _):
      attempt.finish(.noMatch)
      // Suggestions can be older than the vault.
      show(
        message: code == nil ? autofillText("PasskeyNotFound") : autofillText("CodeNotFound"))
    default:
      attempt.finish(.failed)
      // Only the kind of error: a message could name a vault.
      let kind = error as NSError
      logger.error(
        "AutoFill lookup failed: \(kind.domain, privacy: .public) \(kind.code, privacy: .public)")
      show(message: autofillText("VaultsNotRead"), retry: autofillText("TryAgain"))
    }
  }

  private func show(message: String, retry: String? = nil) {
    self.message = message
    self.retry = retry
    sections = []
    tableView.reloadData()
  }

  private var identifiers: [String] { serviceIdentifiers.map(\.identifier) }

  // MARK: - codes

  /// Fills the current code, only if the entry still belongs to the site.
  // AutoFill rule: code-fields
  private func fill(_ query: CodeQuery, fileUuid: String, uuid: String) async throws {
    let answer = try await engine.invoke(
      "fillCode", ["fileUuid": fileUuid, "uuid": uuid, "identifiers": identifiers])
    guard let current = (answer as? [String: Any])?["code"] as? String, !current.isEmpty else {
      throw AutofillEngineError.dart(code: "FAILED", message: "no code")
    }
    guard !isFinished else { return }
    isFinished = true
    query.onFill(current)
    attempt.finish(.code)
  }

  private func pickCode(_ match: Match, for query: CodeQuery) async {
    do {
      try await fill(query, fileUuid: match.fileUuid, uuid: match.uuid)
    } catch {
      show(error)
    }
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

  override func numberOfSections(in tableView: UITableView) -> Int {
    // The button is apart from the message.
    message != nil && retry != nil ? 2 : max(sections.count, 1)
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    guard message == nil else { return 1 }
    return sections.isEmpty ? 0 : sections[section].matches.count
  }

  override func tableView(
    _ tableView: UITableView, viewForHeaderInSection section: Int
  ) -> UIView? {
    guard section < sections.count else { return nil }
    let header = UITableViewHeaderFooterView()
    header.contentConfiguration = Self.small(sections[section].title, weight: .semibold)
    return header
  }

  override func tableView(
    _ tableView: UITableView, viewForFooterInSection section: Int
  ) -> UIView? {
    guard section == tableView.numberOfSections - 1, let text = waitingText else { return nil }
    let footer = UITableViewHeaderFooterView()
    footer.contentConfiguration = Self.small(text)
    return footer
  }

  /// Until the app is opened, a new passkey exists only on this device.
  private var waitingText: String? {
    switch waiting {
    case 0: nil
    case 1: autofillText("OneWaiting")
    default: autofillText("SeveralWaiting", ["count": waiting.formatted()])
    }
  }

  private static func small(
    _ text: String, weight: UIFont.Weight = .regular
  ) -> UIListContentConfiguration {
    var content = UIListContentConfiguration.cell()
    content.text = text
    content.textProperties.font = .autofill(.footnote, weight)
    content.textProperties.color = AutofillColors.onSurfaceVariant
    content.directionalLayoutMargins.leading = 4
    return content
  }

  override func tableView(
    _ tableView: UITableView, cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "credential", for: indexPath)
    var content = UIListContentConfiguration.subtitleCell()
    var background = UIBackgroundConfiguration.listGroupedCell()
    background.backgroundColor = AutofillColors.surfaceContainer
    content.textProperties.font = .autofill(.body)
    content.textProperties.color = AutofillColors.onSurface
    content.secondaryTextProperties.font = .autofill(.footnote)
    content.secondaryTextProperties.color = AutofillColors.onSurfaceVariant
    content.textToSecondaryTextVerticalPadding = 2
    cell.selectionStyle = .default
    cell.accessoryView = nil
    cell.accessibilityTraits = .button
    if let message, indexPath.section == 0 {
      content.text = message
      cell.selectionStyle = .none
      cell.accessibilityTraits = .staticText
    } else if message != nil {
      content.text = retry
      content.textProperties.font = .autofill(.body, .bold)
      content.textProperties.color = AutofillColors.onPrimary
      content.textProperties.alignment = .center
      background.backgroundColor = AutofillColors.primary
    } else {
      let match = sections[indexPath.section].matches[indexPath.row]
      let title = match.label?.isEmpty == false ? match.label : nil
      let account = match.username?.isEmpty == false ? match.username : nil
      // The titles are often the same, so the account comes first. The name of
      // the vault earns its place when several are open: two entries can look
      // identical otherwise.
      content.text = account ?? title ?? autofillText("Untitled")
      content.secondaryText = [account == nil ? nil : title, match.fileName]
        .compactMap { $0 }
        .joined(separator: " · ")
      content.image = UIImage(
        systemName: match.credentialID == nil ? "key.fill" : "person.badge.key.fill")
      content.imageProperties.tintColor = AutofillColors.primary
      content.imageProperties.reservedLayoutSize.width = 28
      cell.accessoryView = Self.arrow()
    }
    cell.contentConfiguration = content
    cell.backgroundConfiguration = background
    return cell
  }

  private static func arrow() -> UIView {
    let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
    arrow.preferredSymbolConfiguration = .init(textStyle: .footnote)
    arrow.tintColor = AutofillColors.onSurfaceVariant
    return arrow
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard !isAnswering else { return }
    if message != nil {
      guard indexPath.section == 1 else { return }
      isAnswering = true
      work = Task {
        defer { isAnswering = false }
        await load()
      }
      return
    }
    guard indexPath.section < sections.count,
      indexPath.row < sections[indexPath.section].matches.count
    else { return }
    let match = sections[indexPath.section].matches[indexPath.row]
    isAnswering = true
    work = Task {
      defer { isAnswering = false }
      if let credentialID = match.credentialID {
        await pickPasskey(match, credentialID)
      } else if let code {
        await pickCode(match, for: code)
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
      show(message: autofillText("EntryNotRead"))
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
      return autofillText("NotRecognized", ["biometry": biometry])
    case .biometryLockout(let biometry):
      // Recoverable, and the recovery is somewhere this extension cannot reach,
      // so say where it is rather than describing the symptom. The name comes
      // from the device: this runs on Touch ID iPhones and on iPads.
      return autofillText("BiometryLocked", ["biometry": biometry])
    case .biometryNotEnrolled:
      return autofillText("BiometryNotSetUp")
    case .mirrorChanging:
      return autofillText("VaultsChanging")
    case .noContainer, .noVaults, .cancelled, .notStored:
      return nil
    }
  }
}
