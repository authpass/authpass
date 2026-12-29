import AuthenticationServices
import Flutter
import UIKit

/// The credential provider itself.
///
/// It owns nothing but the routing: the system opens it for one of three
/// reasons, and each installs the child controller that does the work. The
/// engine is created here and handed down, so a single Dart isolate serves
/// whichever screen appears.
class CredentialProviderViewController: ASCredentialProviderViewController {
  private let engine = AutofillEngine()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = AutofillColors.surface
  }

  /// Set when the system opened us from Settings rather than for a fill.
  /// The two modes are dismissed differently.
  private var isConfiguring = false

  // MARK: - ASCredentialProviderViewController

  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    showPicker(for: serviceIdentifiers)
  }

  /// The list for a website or app which also accepts a passkey.
  override func prepareCredentialList(
    for serviceIdentifiers: [ASCredentialServiceIdentifier],
    requestParameters: ASPasskeyCredentialRequestParameters
  ) {
    let passkey = PasskeyQuery(
      site: requestParameters.relyingPartyIdentifier,
      clientDataHash: requestParameters.clientDataHash,
      allowed: requestParameters.allowedCredentials,
      suggestion: nil)
    let site = ASCredentialServiceIdentifier(identifier: passkey.site, type: .domain)
    showPicker(
      for: serviceIdentifiers.isEmpty ? [site] : serviceIdentifiers, passkey: passkey)
  }

  /// Reached when the user taps one of our QuickType suggestions.
  ///
  /// Registering an identity buys the suggestion, not the fill. iOS asks
  /// `provideCredentialWithoutUserInteraction` first, and the
  /// `userInteractionRequired` answer arrives *here* rather than in
  /// `prepareCredentialList` — so without this override the system presents a
  /// controller nothing has populated, and the user sees a blank screen after
  /// tapping their own credential.
  override func prepareInterfaceToProvideCredential(for credentialRequest: ASCredentialRequest) {
    let site = credentialRequest.credentialIdentity.serviceIdentifier
    switch credentialRequest.type {
    case .password:
      showPicker(for: [site])
    case .passkeyAssertion:
      // Only the passkey the user tapped can answer, never a list.
      guard let request = credentialRequest as? ASPasskeyCredentialRequest,
        let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity,
        let entry = PasskeyQuery.Entry(recordIdentifier: identity.recordIdentifier)
      else { return cancel(.failed) }
      showPicker(
        for: [site],
        passkey: PasskeyQuery(
          site: identity.relyingPartyIdentifier, clientDataHash: request.clientDataHash,
          allowed: [identity.credentialID], suggestion: entry))
    default:
      // One-time codes, and whatever later versions of iOS add.
      cancel(.failed)
    }
  }

  private func showPicker(
    for serviceIdentifiers: [ASCredentialServiceIdentifier], passkey: PasskeyQuery? = nil
  ) {
    let attempt = AutofillOutcomes.Attempt()
    let list = CredentialListViewController(
      attempt: attempt,
      engine: engine,
      serviceIdentifiers: serviceIdentifiers,
      passkey: passkey,
      onPick: { [weak self] credential in
        guard let self else { return }
        self.extensionContext.completeRequest(withSelectedCredential: credential)
        attempt.finish(.password)
      },
      onSign: { [weak self] credential in
        guard let self else { return }
        self.extensionContext.completeAssertionRequest(using: credential)
        attempt.finish(.assertion)
      },
      onCancel: { [weak self] in
        attempt.finish(.cancelled)
        self?.cancel(.userCanceled)
      }
    )

    // Hosted in a navigation controller for the title and cancel button; the
    // system presents this controller, so the picker has to live inside it
    // rather than being presented on top.
    install(UINavigationController(autofillScreen: list))
  }

  /// Reached from Settings > General > AutoFill & Passwords > AuthPass.
  override func prepareInterfaceForExtensionConfiguration() {
    isConfiguring = true

    let configuration = ConfigurationViewController(onDone: { [weak self] in
      self?.extensionContext.completeExtensionConfigurationRequest()
    })
    install(UINavigationController(autofillScreen: configuration))
  }

  /// The fast path arrives in phase 2. Until then always ask for UI, which is
  /// the sanctioned way to bail out of this callback. A passkey always needs it,
  /// for Face ID.
  override func provideCredentialWithoutUserInteraction(for credentialRequest: ASCredentialRequest) {
    cancel(.userInteractionRequired)
  }

  /// The user chose AuthPass to save a new passkey.
  override func prepareInterface(forPasskeyRegistration registrationRequest: ASCredentialRequest) {
    guard let request = registrationRequest as? ASPasskeyCredentialRequest,
      let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity
    else { return cancel(.failed) }
    var excluded: [Data] = []
    if #available(iOS 18.0, *) {
      excluded = request.excludedCredentials?.map(\.credentialID) ?? []
    }
    let passkey = NewPasskey(
      site: identity.relyingPartyIdentifier, account: identity.userName,
      userHandle: identity.userHandle, clientDataHash: request.clientDataHash,
      algorithms: request.supportedAlgorithms.map(\.rawValue), excluded: excluded)
    let screen = NewPasskeyViewController(passkey: passkey, engine: engine) { [weak self] outcome in
      guard let self else { return }
      switch outcome {
      case .created(let credential):
        AutofillOutcomes.shared?.record(.registration)
        self.extensionContext.completeRegistrationRequest(using: credential)
      case .registered:
        AutofillOutcomes.shared?.record(.registrationUnavailable)
        if #available(iOS 18.0, *) {
          self.cancel(.matchedExcludedCredential)
        } else {
          self.cancel(.failed)
        }
      case .cancelled:
        AutofillOutcomes.shared?.record(.registrationCancelled)
        self.cancel(.userCanceled)
      }
    }
    install(UINavigationController(autofillScreen: screen))
  }

  private func install(_ child: UIViewController) {
    addChild(child)
    child.view.frame = view.bounds
    child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(child.view)
    child.didMove(toParent: self)
  }

  private func cancel(_ code: ASExtensionError.Code) {
    if isConfiguring {
      extensionContext.completeExtensionConfigurationRequest()
      return
    }
    extensionContext.cancelRequest(
      withError: NSError(domain: ASExtensionErrorDomain, code: code.rawValue))
  }
}
