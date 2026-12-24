import SwiftUI

struct NewPasskeySheet: View {
  @ObservedObject var model: NewPasskeyModel
  let appIcon: NSImage
  let openAuthPass: () -> Void

  private var title: String { autofillText("NewPasskeyFor", ["site": model.passkey.site]) }

  var body: some View {
    VStack(spacing: 0) {
      switch model.content {
      case .working:
        WorkingView(title: title, account: model.passkey.account, appIcon: appIcon)
      case .saving:
        WorkingView(
          title: title, account: model.passkey.account, note: autofillText("SavingPasskey"),
          appIcon: appIcon)
      case .waiting(let isOpen):
        ProblemView(
          title: isOpen ? autofillText("CannotStorePasskeyTitle") : autofillText("UnlockForPasskeyTitle"),
          message: isOpen ? autofillText("CannotStorePasskey") : autofillText("UnlockForPasskey"),
          appIcon: appIcon)
      case .problem(let problem):
        ProblemView(title: problem.title, message: problem.message, appIcon: appIcon)
      case .form:
        form
      }
      Divider()
      buttons
    }
    .frame(minWidth: 420, minHeight: 320)
    .task { await model.start() }
  }

  private var form: some View {
    VStack(spacing: 8) {
      AppIcon(image: appIcon, size: 64)
      Title(text: title)
      if case let account = displayName(model.passkey.account), !account.isEmpty {
        Text(verbatim: account)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Picker(autofillText("SavePasskeyIn"), selection: $model.vault) {
        ForEach(model.vaults) { vault in
          Text(verbatim: vault.name).tag(Optional(vault))
        }
      }
      .disabled(model.vaults.count == 1)
      .frame(maxWidth: 320)
      .padding(.top, 12)
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var buttons: some View {
    HStack {
      Spacer()
      Button(autofillText("Cancel"), role: .cancel) { model.cancel() }
        .keyboardShortcut(.cancelAction)
      switch model.content {
      case .working, .saving:
        EmptyView()
      case .waiting:
        // The window stays open and continues once AuthPass is ready.
        main(autofillText("OpenAuthPass"), action: openAuthPass)
      case .form:
        main(autofillText("CreatePasskey")) { Task { await model.create() } }
      case .problem(let problem):
        if problem.action != .none {
          main(autofillText("TryAgain")) { Task { await model.start() } }
        }
      }
    }
    .padding(12)
  }

  private func main(_ text: String, action: @escaping () -> Void) -> some View {
    Button(text, action: action)
      .keyboardShortcut(.defaultAction)
      .buttonStyle(.borderedProminent)
      .tint(.authPass)
  }
}
