import AuthenticationServices
import SwiftUI

/// The credential provider macOS starts for Safari and other apps.
///
/// It only decides what a request is and passes the answer back. When it may
/// fill is decided in AutofillUnlock.swift.
final class CredentialProviderViewController: ASCredentialProviderViewController {
  private var request: AutofillRequest?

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
    request?.finish()
  }

  // MARK: - requests

  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    show(.choose, for: Requester(serviceIdentifiers))
  }

  /// A clicked suggestion. This one must not show anything.
  override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
    guard let wanted = Suggestion(credentialRequest) else { return cancel(.failed) }
    Task {
      do {
        guard let entry = wanted.entry else { throw AutofillProblem.entryNotForSite }
        try await AutofillSystem.unlock.get().fillWithoutPrompt(
          entry, sites: wanted.requester.sites
        ) {
          complete($0)
        }
      } catch {
        // macOS asks again with the sheet, which says what is wrong.
        cancel(.userInteractionRequired)
      }
    }
  }

  override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
    guard let wanted = Suggestion(credentialRequest) else { return cancel(.failed) }
    show(wanted.entry.map { .fill($0) } ?? .choose, for: wanted.requester)
  }

  /// Only password requests are answered. Passkeys and one-time codes have types
  /// of their own, and later versions of macOS may add more.
  private struct Suggestion {
    let entry: EntryID?
    let requester: Requester

    init?(_ request: any ASCredentialRequest) {
      guard request.type == .password,
        let identity = request.credentialIdentity as? ASPasswordCredentialIdentity
      else { return nil }
      entry = EntryID(recordIdentifier: identity.recordIdentifier)
      requester = Requester([identity.serviceIdentifier])
    }
  }

  // MARK: - the sheet and the answer

  private func show(_ purpose: AutofillSheetModel.Purpose, for requester: Requester) {
    request?.finish()
    guard case .success(let unlock) = AutofillSystem.unlock else { return cancel(.failed) }
    let request = AutofillRequest(unlock)
    self.request = request
    let model = AutofillSheetModel(
      request: request, purpose: purpose, requester: requester,
      onFill: { [weak self] in self?.complete($0) },
      onCancel: { [weak self] in self?.cancel(.userCanceled) })
    let host = NSHostingView(
      rootView: AutofillSheet(
        model: model, appIcon: AutofillSystem.appIcon, openAuthPass: AutofillSystem.openAuthPass))
    host.frame = view.bounds
    host.autoresizingMask = [.width, .height]
    view.subviews.forEach { $0.removeFromSuperview() }
    view.addSubview(host)
  }

  private func complete(_ credential: FilledCredential) {
    extensionContext.completeRequest(
      withSelectedCredential: ASPasswordCredential(
        user: credential.username, password: credential.password))
  }

  private func cancel(_ code: ASExtensionError.Code) {
    extensionContext.cancelRequest(withError: ASExtensionError(code))
  }
}
