import AuthenticationServices
import SwiftUI

/// The credential provider macOS starts for Safari and other apps.
///
/// It only decides what a request is and passes the answer back. When it may
/// fill is decided in AutofillUnlock.swift.
final class CredentialProviderViewController: ASCredentialProviderViewController {
  /// Ends whatever the window is doing. It can do nothing any more afterwards.
  private var finish: (() -> Void)?
  private var registering = false

  override func loadView() {
    let size = NSSize(width: 460, height: 380)
    view = NSView(frame: NSRect(origin: .zero, size: size))
    // macOS sizes the sheet by these and ignores the frame. Without them it is
    // 0 x 0: nobody can see it, and it blocks the window of the other app.
    let width = view.widthAnchor.constraint(equalToConstant: size.width)
    let height = view.heightAnchor.constraint(equalToConstant: size.height)
    // Not required, in case macOS wants another size.
    width.priority = .defaultHigh
    height.priority = .defaultHigh
    NSLayoutConstraint.activate([width, height])
    preferredContentSize = size
  }

  override func viewDidDisappear() {
    super.viewDidDisappear()
    // The sheet can also go away without a click on Cancel.
    finish?()
  }

  // MARK: - requests

  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    show(.choose, for: Requester(serviceIdentifiers))
  }

  /// The list for a field which asks for a one-time code (TOTP).
  @available(macOS 15.0, *)
  override func prepareOneTimeCodeCredentialList(
    for serviceIdentifiers: [ASCredentialServiceIdentifier]
  ) {
    show(.choose, for: Requester(serviceIdentifiers), onFillCode: completeCode)
  }

  /// The list for a website which also accepts a passkey.
  override func prepareCredentialList(
    for serviceIdentifiers: [ASCredentialServiceIdentifier],
    requestParameters: ASPasskeyCredentialRequestParameters
  ) {
    let passkey = PasskeyQuery(
      site: requestParameters.relyingPartyIdentifier,
      clientDataHash: requestParameters.clientDataHash,
      allowed: requestParameters.allowedCredentials)
    let site = ASCredentialServiceIdentifier(identifier: passkey.site, type: .domain)
    show(
      .choose, for: Requester(serviceIdentifiers.isEmpty ? [site] : serviceIdentifiers),
      passkey: passkey)
  }

  /// The user chose AuthPass to save a new passkey.
  override func prepareInterface(forPasskeyRegistration registrationRequest: any ASCredentialRequest) {
    finish?()
    registering = true
    guard let request = registrationRequest as? ASPasskeyCredentialRequest,
      let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity
    else { return cancel(.failed) }
    var excluded: [Data] = []
    let app: any PasskeySaver
    if #available(macOS 15.0, *) {
      excluded = request.excludedCredentials?.map(\.credentialID) ?? []
      guard let folder = try? AutofillFiles.sharedFolder(),
        let connection = try? AppConnection(folder: folder, app: AutofillSystem.app)
      else { return cancel(.failed) }
      app = connection
    } else {
      app = NoAppConnection()
    }
    let passkey = NewPasskey(
      site: identity.relyingPartyIdentifier, account: identity.userName,
      userHandle: identity.userHandle, clientDataHash: request.clientDataHash,
      algorithms: request.supportedAlgorithms.map(\.rawValue), excluded: excluded)
    let model = NewPasskeyModel(
      passkey: passkey, app: app, makePresence: AutofillSystem.makePresence,
      isScreenLocked: AutofillSystem.isScreenLocked,
      pause: { try? await Task.sleep(for: .seconds(1)) },
      onCreate: { [weak self] in self?.complete($0, for: passkey) },
      onRegistered: { [weak self] in
        if #available(macOS 15.0, *) {
          self?.cancel(.matchedExcludedCredential)
        }
      },
      onCancel: { [weak self] in self?.cancel(.userCanceled) })
    finish = { model.finish() }
    show(
      NewPasskeySheet(
        model: model, appIcon: AutofillSystem.appIcon, openAuthPass: AutofillSystem.openAuthPass))
  }

  /// A clicked suggestion. This one must not show anything.
  override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
    registering = false
    guard let wanted = Suggestion(credentialRequest) else { return cancel(.failed) }
    // A passkey always needs Touch ID, and there is no way to ask for it here.
    guard wanted.passkey == nil else { return cancel(.userInteractionRequired) }
    Task {
      do {
        guard let entry = wanted.entry else { throw AutofillProblem.entryNotForSite }
        let unlock = try AutofillSystem.unlock.get()
        let sites = wanted.requester.sites
        if #available(macOS 15.0, *), wanted.isCode {
          try await unlock.fillWithoutPrompt(entry, sites: sites) { completeCode($0) }
        } else {
          try await unlock.fillWithoutPrompt(entry, sites: sites) { complete($0) }
        }
      } catch {
        // macOS asks again with the sheet, which says what is wrong.
        cancel(.userInteractionRequired)
      }
    }
  }

  override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
    registering = false
    guard let wanted = Suggestion(credentialRequest) else { return cancel(.failed) }
    var onFillCode: ((FilledCode) -> Void)?
    if #available(macOS 15.0, *), wanted.isCode {
      onFillCode = completeCode
    }
    show(
      wanted.entry.map { .fill($0) } ?? .choose, for: wanted.requester, passkey: wanted.passkey,
      account: wanted.entry == nil ? nil : credentialRequest.credentialIdentity.user,
      onFillCode: onFillCode)
  }

  /// Passwords, passkeys and one-time codes (TOTP). Later versions of macOS may
  /// add more.
  private struct Suggestion {
    let entry: EntryID?
    let requester: Requester
    let passkey: PasskeyQuery?
    let isCode: Bool

    init?(_ request: any ASCredentialRequest) {
      requester = Requester([request.credentialIdentity.serviceIdentifier])
      if #available(macOS 15.0, *), request.type == .oneTimeCode {
        guard let identity = request.credentialIdentity as? ASOneTimeCodeCredentialIdentity
        else { return nil }
        entry = EntryID(recordIdentifier: identity.recordIdentifier)
        passkey = nil
        isCode = true
        return
      }
      isCode = false
      switch request.type {
      case .password:
        guard let identity = request.credentialIdentity as? ASPasswordCredentialIdentity
        else { return nil }
        entry = EntryID(recordIdentifier: identity.recordIdentifier)
        passkey = nil
      case .passkeyAssertion:
        // Only the passkey the user clicked can answer, never a list.
        guard let request = request as? ASPasskeyCredentialRequest,
          let identity = request.credentialIdentity as? ASPasskeyCredentialIdentity,
          let entry = EntryID(recordIdentifier: identity.recordIdentifier)
        else { return nil }
        self.entry = entry
        passkey = PasskeyQuery(
          site: identity.relyingPartyIdentifier, clientDataHash: request.clientDataHash,
          allowed: [identity.credentialID])
      default:
        return nil
      }
    }
  }

  // MARK: - the sheet and the answer

  private func show(
    _ purpose: AutofillSheetModel.Purpose, for requester: Requester, passkey: PasskeyQuery? = nil,
    account: String? = nil, onFillCode: ((FilledCode) -> Void)? = nil
  ) {
    finish?()
    registering = false
    guard case .success(let unlock) = AutofillSystem.unlock else { return cancel(.failed) }
    let request = AutofillRequest(unlock)
    finish = { request.finish() }
    let model = AutofillSheetModel(
      request: request, purpose: purpose, requester: requester, passkey: passkey,
      account: account,
      onFill: { [weak self] in self?.complete($0) },
      onFillCode: onFillCode,
      onSign: { [weak self] in
        guard let passkey else { return }
        self?.complete($0, for: passkey)
      },
      onCancel: { [weak self] in self?.cancel(.userCanceled) })
    show(
      AutofillSheet(
        model: model, appIcon: AutofillSystem.appIcon, openAuthPass: AutofillSystem.openAuthPass))
  }

  private func show(_ sheet: some View) {
    let host = NSHostingView(rootView: sheet)
    host.frame = view.bounds
    host.autoresizingMask = [.width, .height]
    view.subviews.forEach { $0.removeFromSuperview() }
    view.addSubview(host)
  }

  private func complete(_ credential: FilledCredential) {
    AutofillOutcomes.shared?.record(.password)
    extensionContext.completeRequest(
      withSelectedCredential: ASPasswordCredential(
        user: credential.username, password: credential.password))
  }

  @available(macOS 15.0, *)
  private var completeCode: (FilledCode) -> Void {
    { [weak self] filled in
      guard let self else { return }
      AutofillOutcomes.shared?.record(.code)
      extensionContext.completeOneTimeCodeRequest(
        using: ASOneTimeCodeCredential(code: filled.code))
    }
  }

  private func complete(_ signed: SignedPasskey, for passkey: PasskeyQuery) {
    AutofillOutcomes.shared?.record(.assertion)
    extensionContext.completeAssertionRequest(
      using: ASPasskeyAssertionCredential(
        userHandle: signed.userHandle, relyingParty: passkey.site, signature: signed.signature,
        clientDataHash: passkey.clientDataHash, authenticatorData: signed.authenticatorData,
        credentialID: signed.credentialID))
  }

  private func complete(_ created: CreatedPasskey, for passkey: NewPasskey) {
    AutofillOutcomes.shared?.record(.registration)
    extensionContext.completeRegistrationRequest(
      using: ASPasskeyRegistrationCredential(
        relyingParty: passkey.site, clientDataHash: passkey.clientDataHash,
        credentialID: created.credentialID, attestationObject: created.attestationObject))
  }

  private func cancel(_ code: ASExtensionError.Code) {
    // A silent request can continue in the sheet. Count only terminal answers.
    if code != .userInteractionRequired {
      let outcome: AutofillOutcomes.Outcome
      if code == .userCanceled {
        outcome = registering ? .registrationCancelled : .cancelled
      } else if #available(macOS 15.0, *), code == .matchedExcludedCredential {
        outcome = .registrationUnavailable
      } else {
        outcome = registering ? .registrationFailed : .failed
      }
      AutofillOutcomes.shared?.record(outcome)
    }
    extensionContext.cancelRequest(withError: ASExtensionError(code))
  }
}
