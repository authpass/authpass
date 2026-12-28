import AuthenticationServices
import UIKit

/// What iOS shows when AuthPass is switched on in
/// Settings › General › AutoFill & Passwords, and whenever it is tapped there
/// afterwards.
///
/// It is the first thing a user sees after enabling autofill, and the only
/// place the extension can explain itself before a fill request arrives. So it
/// answers one question — is this actually going to work? — by reporting what
/// the extension can see right now, rather than showing a welcome screen that
/// would look identical whether or not anything was set up.
final class ConfigurationViewController: AutofillPage {
  init(onDone: @escaping () -> Void) {
    self.onDone = onDone
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private let onDone: () -> Void

  override func viewDidLoad() {
    super.viewDidLoad()
    describeState()
  }

  /// Reads the same manifest and keychain the fill path reads.
  ///
  /// Deliberately the real lookup rather than a summary written by the app:
  /// if the container is unreachable or a key is missing, this screen says so
  /// at the moment the user is looking, instead of the failure surfacing later
  /// as an empty password list in Safari with no explanation.
  ///
  /// Prompt-free, though. This asks which vaults have a key, not what the keys
  /// are, and that question is answerable from keychain *attributes* without
  /// decrypting anything. Opening a settings screen is not a moment to demand
  /// Face ID.
  private func describeState() {
    let statuses: [AutofillVaultStore.VaultStatus]
    do {
      statuses = try AutofillVaultStore.statuses()
    } catch AutofillVaultStore.StoreError.noVaults {
      // No manifest at all, which is what "nothing has been enabled yet" looks
      // like — not a failure, and the state every user starts in.
      return show(title: autofillText("SetupEmptyTitle"), text: autofillText("SetupEmpty"))
    } catch AutofillVaultStore.StoreError.noContainer {
      // The app group entitlement is missing from this build.
      return show(
        title: autofillText("SetupBrokenTitle"), text: autofillText("SetupNoContainer"))
    } catch {
      // A manifest that exists but will not parse — worth showing verbatim,
      // since nothing the user can do in the app will fix it.
      return show(
        title: autofillText("SetupBrokenTitle"),
        text: autofillText("SetupUnreadable") + "\n\n" + error.localizedDescription)
    }

    let ready = statuses.filter { $0.hasKey }
    guard !ready.isEmpty else {
      // The manifest listed databases but none had a usable key: either the
      // app has not cached one yet, or every one of them went stale when the
      // database was saved somewhere else.
      return show(title: autofillText("SetupNoKeyTitle"), text: autofillText("SetupNoKey"))
    }
    show(
      title: autofillText("SetupReadyTitle"), text: autofillText("SetupReady"),
      vaults: ready.map(\.name))
  }

  private func show(title: String, text: String, vaults: [String] = []) {
    layOut(AutofillHeader(keyHeight: 64, caption: autofillText("AutoFill"), title: title))
    let explanation = UILabel(text, .body, color: AutofillColors.onSurface)
    content.addArrangedSubview(explanation)
    if !vaults.isEmpty {
      let rows = UIStackView(arrangedSubviews: vaults.map(row))
      rows.axis = .vertical
      rows.spacing = 18
      content.setCustomSpacing(16, after: explanation)
      content.addArrangedSubview(AutofillBox(rows, color: AutofillColors.surfaceContainer))
      content.setCustomSpacing(12, after: content.arrangedSubviews.last!)
      content.addArrangedSubview(note(autofillText("SetupChange"), symbol: "info.circle"))
    }
    content.setCustomSpacing(20, after: content.arrangedSubviews.last!)
    content.addArrangedSubview(mainButton(autofillText("Done"), action: onDone))
  }

  private func row(_ vault: String) -> UIView {
    let ready = UIImageView(image: UIImage(systemName: "checkmark"))
    ready.preferredSymbolConfiguration = .init(textStyle: .body)
    ready.tintColor = AutofillColors.success
    ready.setContentHuggingPriority(.required, for: .horizontal)
    ready.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = UIStackView(
      arrangedSubviews: [UILabel(vault, .body, color: AutofillColors.onSurface), ready])
    row.alignment = .firstBaseline
    row.spacing = 13
    return row
  }
}
