import AuthenticationServices
import Flutter
import UIKit
import os

/// What a website or app asks for. iOS has checked that it may use this site.
struct NewPasskey {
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

/// Creates a passkey after the user agreed and was verified.
///
/// The extension must not write to a vault. It stores the new passkey in an
/// encrypted file, and the app adds it to the vault when it is opened next. The
/// screen says so before anything is created, because until then the passkey
/// exists only on this device.
///
/// Never log anything about a request.
final class NewPasskeyViewController: UIViewController {
  enum Outcome {
    case created(ASPasskeyRegistrationCredential)
    /// A vault has one of the `excluded` passkeys.
    case registered
    case cancelled
  }

  private let passkey: NewPasskey
  private let engine: AutofillEngine
  private let onFinish: (Outcome) -> Void

  private var vaults: [AutofillVaultStore.VaultStatus] = []
  private var vault: AutofillVaultStore.VaultStatus?
  private var isFinished = false
  private var work: Task<Void, Never>?

  private let note = UILabel()
  private let problem = UILabel()
  private let vaultButton = UIButton(configuration: .gray())
  private let createButton = UIButton(configuration: .borderedProminent())

  private let logger = Logger(
    subsystem: "design.codeux.authpass", category: "autofill")

  init(passkey: NewPasskey, engine: AutofillEngine, onFinish: @escaping (Outcome) -> Void) {
    self.passkey = passkey
    self.engine = engine
    self.onFinish = onFinish
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "AuthPass"
    view.backgroundColor = .systemBackground
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    layOut()
    findVaults()
  }

  @objc private func cancelTapped() {
    finish(.cancelled)
  }

  private func finish(_ outcome: Outcome) {
    guard !isFinished else { return }
    isFinished = true
    work?.cancel()
    onFinish(outcome)
  }

  // MARK: - creating

  /// Only names, so this needs no Face ID. Whether there is a key for a vault
  /// turns out after that, because iOS may hide the protected keys until then.
  private func findVaults() {
    let all = (try? AutofillVaultStore.statuses()) ?? []
    vaults = all.filter { $0.canTakePasskeys }
    vault = vaults.first
    guard passkey.algorithms.contains(Self.es256) else {
      return stop("This website or app doesn't accept the kind of passkey AuthPass creates.")
    }
    guard vault != nil else {
      return stop(
        all.isEmpty
          ? "Open AuthPass and enable AutoFill for a vault. Then try again."
          : "AuthPass can't save a passkey in your vaults right now. Open your vault in "
            + "AuthPass once, then try again.")
    }
    showVault()
  }

  /// The only kind AuthPass creates.
  private static let es256 = -7

  @objc private func createTapped() {
    guard let vault, createButton.isEnabled else { return }
    problem.isHidden = true
    setBusy(true)
    work = Task {
      defer { setBusy(false) }
      do {
        try await create(in: vault)
      } catch {
        show(error)
      }
    }
  }

  private func create(in vault: AutofillVaultStore.VaultStatus) async throws {
    // For this request only. The answer tells the site that the user was
    // verified, and what it refuses tells which accounts exist.
    let hasVaults = try await AutofillVaultStore.withVaults(
      reason: "Create a passkey for \(passkey.site)"
    ) { vaults in
      try engine.start()
      _ = try await engine.invoke(
        "openVaults", ["vaults": vaults.map { $0.channelArguments }])
    }
    guard hasVaults, !isFinished else {
      if !isFinished { throw AutofillVaultStore.StoreError.noVaults }
      return
    }
    let secret = try AutofillVaultStore.newSecret()
    guard
      let created = try await engine.invoke(
        "createPasskey",
        [
          "fileUuid": vault.fileUuid,
          "rpId": passkey.site,
          "userHandle": FlutterStandardTypedData(bytes: passkey.userHandle),
          "username": passkey.account,
          "algorithms": passkey.algorithms,
          "excluded": passkey.excluded.map { FlutterStandardTypedData(bytes: $0) },
          "secret": FlutterStandardTypedData(bytes: secret),
        ]) as? [String: Any],
      let credentialID = (created["credentialId"] as? FlutterStandardTypedData)?.data,
      let attestation = (created["attestationObject"] as? FlutterStandardTypedData)?.data
    else {
      throw AutofillEngineError.dart(code: "FAILED", message: "no passkey")
    }
    // Cancelled meanwhile. Nothing is stored yet, so nothing is left behind.
    guard !isFinished else { return }
    // Missing if this passkey was created a moment ago and the site never got it.
    // From here on the passkey exists, so the site has to get it.
    navigationItem.rightBarButtonItem?.isEnabled = false
    defer { navigationItem.rightBarButtonItem?.isEnabled = true }
    if let sealed = (created["sealed"] as? FlutterStandardTypedData)?.data {
      try AutofillVaultStore.storeNewPasskey(sealed, secret: secret, fileUuid: vault.fileUuid)
    }
    await suggest(created, credentialID: credentialID)
    finish(
      .created(
        ASPasskeyRegistrationCredential(
          relyingParty: passkey.site, clientDataHash: passkey.clientDataHash,
          credentialID: credentialID, attestationObject: attestation)))
  }

  /// iOS only offers the passkeys it knows. The app publishes all of them again
  /// later, so a failure here only costs the suggestion until then.
  private func suggest(_ created: [String: Any], credentialID: Data) async {
    guard let fileUuid = created["fileUuid"] as? String,
      let uuid = created["uuid"] as? String,
      let username = created["username"] as? String
    else { return }
    try? await ASCredentialIdentityStore.shared.saveCredentialIdentities([
      ASPasskeyCredentialIdentity(
        relyingPartyIdentifier: passkey.site, userName: username,
        credentialID: credentialID, userHandle: passkey.userHandle,
        recordIdentifier: "\(fileUuid):\(uuid)")
    ])
  }

  // MARK: - what the user sees

  private func show(_ error: Error) {
    guard !isFinished else { return }
    switch error {
    case AutofillVaultStore.StoreError.cancelled:
      // Back to the button, without a word about it.
      break
    case let error as AutofillVaultStore.StoreError where error.explanation != nil:
      show(problem: error.explanation!)
    case AutofillVaultStore.StoreError.noVaults, AutofillEngineError.dart(code: "NOT_OPEN", _):
      show(problem: "AuthPass could not open this vault. Open it in AuthPass once, then try again.")
    case AutofillEngineError.dart(code: "REGISTERED", _):
      finish(.registered)
    case AutofillEngineError.dart(code: "EXISTS", _):
      show(
        problem: "Your vault has a passkey for this account. To replace it, delete the old one "
          + "in AuthPass first, then try again.")
    case AutofillEngineError.dart(code: "NOT_SUPPORTED", _):
      stop("This website or app doesn't accept the kind of passkey AuthPass creates.")
    default:
      // Only the kind of error: a message could name an account.
      let kind = error as NSError
      logger.error(
        "creating a passkey failed: \(kind.domain, privacy: .public) \(kind.code, privacy: .public)")
      show(problem: "AuthPass could not create the passkey. Nothing was saved.")
    }
  }

  private func show(problem text: String) {
    problem.text = text
    problem.isHidden = false
    UIAccessibility.post(notification: .layoutChanged, argument: problem)
  }

  /// Trying again would not help.
  private func stop(_ text: String) {
    show(problem: text)
    note.isHidden = true
    vaultButton.isHidden = true
    createButton.isHidden = true
  }

  private func setBusy(_ isBusy: Bool) {
    createButton.isEnabled = !isBusy
    createButton.configuration?.showsActivityIndicator = isBusy
    vaultButton.isEnabled = !isBusy && vaults.count > 1
  }

  private func showVault() {
    vaultButton.configuration?.title = vault?.name
    vaultButton.isEnabled = vaults.count > 1
    vaultButton.showsMenuAsPrimaryAction = true
    vaultButton.menu = UIMenu(
      children: vaults.map { item in
        UIAction(title: item.name, state: item.fileUuid == vault?.fileUuid ? .on : .off) {
          [weak self] _ in
          self?.vault = item
          self?.showVault()
        }
      })
  }

  private func layOut() {
    let icon = UIImageView(image: UIImage(systemName: "person.badge.key.fill"))
    icon.preferredSymbolConfiguration = .init(pointSize: 48)
    icon.contentMode = .scaleAspectFit
    icon.isAccessibilityElement = false

    let heading = label(
      "Create a passkey for \(passkey.site)?", style: .title2, color: .label)
    heading.accessibilityTraits = .header
    // Chosen by the website, so it may contain anything.
    let account = label(Self.clean(passkey.account), style: .body, color: .secondaryLabel)
    account.numberOfLines = 1
    account.isHidden = account.text?.isEmpty != false

    configure(
      note,
      "AuthPass adds the passkey to your vault the next time you open AuthPass. Until then it "
        + "only works on this device.", style: .footnote, color: .secondaryLabel)
    configure(problem, nil, style: .callout, color: .systemRed)
    problem.isHidden = true

    vaultButton.configuration?.image = UIImage(systemName: "lock.square")
    vaultButton.configuration?.imagePadding = 8
    vaultButton.accessibilityLabel = "Vault"
    createButton.configuration?.title = "Create passkey"
    createButton.configuration?.buttonSize = .large
    createButton.configuration?.imagePadding = 8
    createButton.addTarget(self, action: #selector(createTapped), for: .touchUpInside)

    let stack = UIStackView(
      arrangedSubviews: [icon, heading, account, vaultButton, note, problem, createButton])
    stack.axis = .vertical
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    // Large text and small phones need more than one screen.
    let scroll = UIScrollView()
    scroll.translatesAutoresizingMaskIntoConstraints = false
    scroll.addSubview(stack)
    view.addSubview(scroll)
    let content = scroll.contentLayoutGuide
    let width = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
    width.priority = .defaultHigh
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
      stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
      stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
      width,
    ])
  }

  private func label(_ text: String, style: UIFont.TextStyle, color: UIColor) -> UILabel {
    let label = UILabel()
    configure(label, text, style: style, color: color)
    return label
  }

  private func configure(
    _ label: UILabel, _ text: String?, style: UIFont.TextStyle, color: UIColor
  ) {
    label.text = text
    label.font = .preferredFont(forTextStyle: style)
    label.adjustsFontForContentSizeCategory = true
    label.textColor = color
    label.textAlignment = .center
    label.numberOfLines = 0
  }

  /// Removes controls, and characters that hide or reorder text.
  private static func clean(_ text: String) -> String {
    let scalars = text.unicodeScalars.filter {
      switch $0.properties.generalCategory {
      case .control, .format, .lineSeparator, .paragraphSeparator: false
      default: true
      }
    }
    return String(String.UnicodeScalarView(scalars.prefix(100)))
      .trimmingCharacters(in: .whitespaces)
  }
}
