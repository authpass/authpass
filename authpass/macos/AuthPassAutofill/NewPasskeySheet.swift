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
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 10) {
        AppIcon(image: appIcon, size: 40)
        Text(autofillText("NewPasskey")).font(.title3.bold())
      }
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
        row(autofillText("Site")) {
          // Never cut off: the end of an address says whose site it is.
          Text(verbatim: model.passkey.site)
            .bold()
            .fixedSize(horizontal: false, vertical: true)
        }
        if case let account = displayName(model.passkey.account), !account.isEmpty {
          row(autofillText("Account")) {
            Text(verbatim: account).lineLimit(2)
          }
        }
        row(autofillText("SavePasskeyIn")) { vaults }
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func row(_ label: String, @ViewBuilder value: () -> some View) -> some View {
    GridRow {
      Text(verbatim: label)
        .foregroundStyle(.secondary)
        .gridColumnAlignment(.trailing)
      value()
        .frame(maxWidth: 280, alignment: .leading)
    }
  }

  /// All of them at a glance, so that a wrong choice is noticed.
  @ViewBuilder
  private var vaults: some View {
    if model.vaults.count == 1 {
      Text(verbatim: model.vaults[0].name)
    } else if model.vaults.count <= 6 {
      picker.pickerStyle(.radioGroup)
    } else {
      picker
    }
  }

  private var picker: some View {
    Picker(autofillText("SavePasskeyIn"), selection: $model.vault) {
      ForEach(model.vaults) { vault in
        Text(verbatim: vault.name).tag(Optional(vault))
      }
    }
    .labelsHidden()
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
