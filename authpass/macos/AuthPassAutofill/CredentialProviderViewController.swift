import AuthenticationServices
import SwiftUI

/// The credential provider macOS starts for Safari and other apps.
///
/// It cannot fill yet. It only shows that the extension is part of the app and
/// that its Dart code runs, so releases are built without it: see
/// Runner/Configs/Autofill.xcconfig.
final class CredentialProviderViewController: ASCredentialProviderViewController {
  private let engine = AutofillEngine()

  override func loadView() {
    view = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 160))
  }

  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    showStatus()
  }

  override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
    showStatus()
  }

  override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
    cancel(.userInteractionRequired)
  }

  private func showStatus() {
    Task {
      let running: Bool
      do {
        try engine.start()
        running = try await engine.invoke("ping") as? String == "pong"
      } catch {
        running = false
      }
      let status = StatusView(running: running) { [weak self] in
        self?.cancel(.userCanceled)
      }
      let host = NSHostingView(rootView: status)
      host.frame = view.bounds
      host.autoresizingMask = [.width, .height]
      view.addSubview(host)
    }
  }

  private func cancel(_ code: ASExtensionError.Code) {
    extensionContext.cancelRequest(withError: ASExtensionError(code))
  }
}

private struct StatusView: View {
  let running: Bool
  let onCancel: () -> Void

  var body: some View {
    VStack(spacing: 16) {
      Text(running ? "AuthPass cannot fill passwords yet." : "AuthPass AutoFill could not start.")
      Button("Cancel", role: .cancel, action: onCancel)
        .keyboardShortcut(.cancelAction)
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
