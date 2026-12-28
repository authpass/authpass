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
final class NewPasskeyViewController: AutofillPage {
  enum Outcome {
    case created(ASPasskeyRegistrationCredential)
    /// A vault has one of the `excluded` passkeys.
    case registered
    case cancelled
  }

  private let passkey: NewPasskey
  private let engine: AutofillEngine
  private let onFinish: (Outcome) -> Void

  /// None is chosen in advance: that one could be wrong without being noticed.
  // AutoFill rule: passkey-vault (docs/autofill/rules.md)
  private var vaults: [AutofillVaultStore.VaultStatus] = []
  private var state = State.choosing(nil) {
    didSet { showState(after: oldValue) }
  }
  private var isFinished = false
  private var work: Task<Void, Never>?

  private enum State {
    /// Every vault is a button, below what went wrong the last time.
    case choosing(Problem?)
    case creating(in: AutofillVaultStore.VaultStatus)
    /// Trying again cannot help.
    case stopped(String)
  }

  private struct Problem {
    let text: String
    /// The vault it is about, if another one could still work.
    var fileUuid: String?
  }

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
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
    layOut(
      AutofillHeader(
        keyHeight: 64, caption: autofillText("NewPasskeyFor"), title: passkey.site,
        account: displayName(passkey.account)))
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
    if !passkey.algorithms.contains(Self.es256) {
      state = .stopped(autofillText("PasskeyNotAccepted"))
    } else if vaults.isEmpty {
      state = .stopped(
        all.isEmpty ? autofillText("NoVaultsForPasskey") : autofillText("CannotStorePasskey"))
    } else {
      state = .choosing(nil)
    }
  }

  /// The only kind AuthPass creates.
  private static let es256 = -7

  private func choose(_ vault: AutofillVaultStore.VaultStatus) {
    // A second tap must not create another one.
    guard case .choosing = state, !isFinished else { return }
    state = .creating(in: vault)
    work = Task {
      do {
        try await create(in: vault)
      } catch {
        show(error, vault)
      }
      if case .creating = state {
        state = .choosing(nil)
      }
    }
  }

  private func create(in vault: AutofillVaultStore.VaultStatus) async throws {
    // For this request only. The answer tells the site that the user was
    // verified, and what it refuses tells which accounts exist.
    let hasVaults = try await AutofillVaultStore.withVaults(
      reason: autofillText("FaceIdCreateReason", ["site": passkey.site])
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
    navigationItem.leftBarButtonItem?.isEnabled = false
    defer { navigationItem.leftBarButtonItem?.isEnabled = true }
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

  private func show(_ error: Error, _ vault: AutofillVaultStore.VaultStatus) {
    guard !isFinished else { return }
    switch error {
    case AutofillVaultStore.StoreError.cancelled:
      // Back to the vaults, without a word about it.
      state = .choosing(nil)
    case let error as AutofillVaultStore.StoreError where error.explanation != nil:
      state = .choosing(Problem(text: error.explanation!))
    case AutofillVaultStore.StoreError.noVaults, AutofillEngineError.dart(code: "NOT_OPEN", _):
      state = .choosing(
        Problem(text: autofillText("VaultNotOpened"), fileUuid: vault.fileUuid))
    case AutofillEngineError.dart(code: "REGISTERED", _):
      finish(.registered)
    case AutofillEngineError.dart(code: "EXISTS", _):
      state = .choosing(Problem(text: autofillText("PasskeyExists")))
    case AutofillEngineError.dart(code: "NOT_SUPPORTED", _):
      state = .stopped(autofillText("PasskeyNotAccepted"))
    default:
      // Only the kind of error: a message could name an account.
      let kind = error as NSError
      logger.error(
        "creating a passkey failed: \(kind.domain, privacy: .public) \(kind.code, privacy: .public)")
      state = .choosing(Problem(text: autofillText("PasskeyFailed")))
    }
  }

  private func showState(after last: State) {
    content.arrangedSubviews.forEach { $0.removeFromSuperview() }
    switch state {
    case .choosing(let problem):
      // Back from Face ID.
      if case .creating(let vault) = last {
        showVaults(problem: problem, toRead: vault)
      } else {
        showVaults(problem: problem)
      }
    case .creating(let vault):
      showVaults(creatingIn: vault, toRead: vault)
    case .stopped(let text):
      let box = problemBox(text)
      content.addArrangedSubview(box)
      content.addArrangedSubview(
        mainButton(autofillText("Close")) { [weak self] in self?.finish(.cancelled) })
      UIAccessibility.post(notification: .layoutChanged, argument: box)
    }
  }

  /// The buttons are new each time, so VoiceOver has to be told where to go on:
  /// with the problem, or else with the button of `current`.
  private func showVaults(
    problem: Problem? = nil, creatingIn busy: AutofillVaultStore.VaultStatus? = nil,
    toRead current: AutofillVaultStore.VaultStatus? = nil
  ) {
    if vaults.count > 1 {
      let question = UILabel(
        autofillText("WhichVault"), .headline, .bold, color: AutofillColors.onSurface)
      question.accessibilityTraits = .header
      content.addArrangedSubview(question)
    }
    let hint = note(
      autofillText("OpenAfterwards"),
      symbol: traitCollection.userInterfaceIdiom == .pad ? "ipad" : "iphone")
    content.addArrangedSubview(hint)
    content.setCustomSpacing(14, after: hint)

    var toRead: UIView?
    if let problem, vaults.count == 1 || problem.fileUuid == nil {
      let box = problemBox(problem.text)
      content.addArrangedSubview(box)
      toRead = box
    }
    if let only = vaults.first, vaults.count == 1 {
      let button = mainButton(autofillText("CreateInVault", ["vault": only.name])) {
        [weak self] in self?.choose(only)
      }
      button.configuration?.showsActivityIndicator = busy != nil
      setEnabled(button, busy == nil)
      content.addArrangedSubview(button)
      if toRead == nil, current != nil {
        toRead = button
      }
    } else {
      for vault in vaults {
        let isBusy = busy?.fileUuid == vault.fileUuid
        let failed = problem?.fileUuid == vault.fileUuid ? problem?.text : nil
        let button = VaultButton(vault.name, problem: failed, isBusy: isBusy) {
          [weak self] in self?.choose(vault)
        }
        setEnabled(button, busy == nil)
        button.alpha = busy == nil || isBusy ? 1 : 0.5
        content.addArrangedSubview(button)
        if failed != nil || (toRead == nil && current?.fileUuid == vault.fileUuid) {
          toRead = button
        }
      }
    }
    if let toRead {
      UIAccessibility.post(notification: .layoutChanged, argument: toRead)
    }
  }

  /// Not `isEnabled`, which would also turn the button gray.
  private func setEnabled(_ button: UIButton, _ isEnabled: Bool) {
    button.isUserInteractionEnabled = isEnabled
    button.accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
  }

  private func problemBox(_ text: String) -> UIView {
    AutofillBox(
      UILabel(text, .subheadline, color: AutofillColors.onErrorContainer),
      color: AutofillColors.errorContainer)
  }
}

/// Creates the passkey in one vault.
private final class VaultButton: UIButton {
  convenience init(
    _ name: String, problem: String?, isBusy: Bool, action: @escaping () -> Void
  ) {
    var look = UIButton.Configuration.filled()
    look.title = name
    look.titleTextAttributesTransformer = Self.font(.body, .bold)
    look.subtitle = problem
    look.subtitleTextAttributesTransformer = Self.font(.footnote, .regular)
    look.image = UIImage(
      systemName: problem == nil ? "lock" : "exclamationmark.triangle",
      withConfiguration: UIImage.SymbolConfiguration(textStyle: .body))
    look.imagePadding = 13
    look.titlePadding = 2
    look.titleAlignment = .leading
    look.showsActivityIndicator = isBusy
    look.baseBackgroundColor =
      problem == nil ? AutofillColors.primaryContainer : AutofillColors.errorContainer
    look.baseForegroundColor =
      problem == nil ? AutofillColors.onPrimaryContainer : AutofillColors.onErrorContainer
    look.background.cornerRadius = 14
    look.cornerStyle = .fixed
    look.contentInsets = .init(top: 13, leading: 16, bottom: 13, trailing: 44)
    self.init(configuration: look, primaryAction: UIAction { _ in action() })
    contentHorizontalAlignment = .leading
    accessibilityLabel = name
    accessibilityValue = problem
    accessibilityHint = autofillText("VaultHint")

    let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
    arrow.preferredSymbolConfiguration = .init(textStyle: .footnote)
    arrow.tintColor = look.baseForegroundColor
    arrow.translatesAutoresizingMaskIntoConstraints = false
    addSubview(arrow)
    NSLayoutConstraint.activate([
      heightAnchor.constraint(greaterThanOrEqualToConstant: 58),
      arrow.centerYAnchor.constraint(equalTo: centerYAnchor),
      arrow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
    ])
  }

  private static func font(
    _ style: UIFont.TextStyle, _ weight: UIFont.Weight
  ) -> UIConfigurationTextAttributesTransformer {
    .init { attributes in
      var attributes = attributes
      attributes.font = .autofill(style, weight)
      return attributes
    }
  }
}
