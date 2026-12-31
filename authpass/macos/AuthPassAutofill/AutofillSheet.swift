import SwiftUI

struct AutofillSheet: View {
  @ObservedObject var model: AutofillSheetModel
  let appIcon: NSImage
  let openAuthPass: () -> Void

  @State private var selection: EntryRow.ID?

  var body: some View {
    VStack(spacing: 0) {
      switch model.content {
      case .working:
        WorkingView(title: model.title, account: model.account, appIcon: appIcon)
      case .problem(let problem):
        ProblemView(title: problem.title, message: problem.message, appIcon: appIcon)
      case .entries:
        entries
      }
      Divider()
      buttons
    }
    .frame(minWidth: 420, minHeight: 320)
    .task { await model.start() }
    .onChange(of: model.rows) {
      // Signing in with a passkey should only need Return.
      if !model.rows.contains(where: { $0.id == selection }) {
        selection = model.rows.first.flatMap { $0.id.isPasskey ? $0.id : nil }
      }
    }
  }

  private var entries: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        AppIcon(image: appIcon, size: 28)
        Title(text: model.title)
      }
      TextField(autofillText("Search"), text: $model.searchText)
        .textFieldStyle(.roundedBorder)
        .onChange(of: model.searchText) {
          Task { await model.search() }
        }
      if model.rows.isEmpty {
        Text(model.searchText.isEmpty ? autofillText("NoMatch") : autofillText("NothingFound"))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        List(model.rows, selection: $selection) { row in
          EntryView(row: row, isSelected: row.id == selection)
        }
        .contextMenu(forSelectionType: EntryRow.ID.self) { _ in
        } primaryAction: { ids in
          fill(ids.first)
        }
      }
      if !model.unavailable.isEmpty {
        Text(autofillText("Unavailable", ["databases": model.unavailable.formatted()]))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding([.horizontal, .top], 16)
    .padding(.bottom, 8)
    .alert(
      autofillText("OtherSiteTitle"),
      isPresented: Binding(
        get: { model.unconfirmed != nil }, set: { if !$0 { model.unconfirmed = nil } }),
      presenting: model.unconfirmed
    ) { row in
      // Destructive, so that Return does not choose it.
      Button(autofillText("FillAnyway"), role: .destructive) {
        Task { await model.confirm(row) }
      }
      Button(autofillText("Cancel"), role: .cancel) {}
    } message: { row in
      let names = ["entry": row.title, "site": model.requester.name ?? ""]
      Text(
        model.isForCode
          ? autofillText("OtherSiteCode", names) : autofillText("OtherSite", names))
    }
  }

  private var buttons: some View {
    HStack {
      Spacer()
      Button(autofillText("Cancel"), role: .cancel) { model.cancel() }
        .keyboardShortcut(.cancelAction)
      switch model.content {
      case .working:
        EmptyView()
      case .entries:
        Button(selection?.isPasskey == true ? autofillText("SignIn") : autofillText("Fill")) {
          fill(selection)
        }
        .keyboardShortcut(.defaultAction)
        .buttonStyle(.borderedProminent)
        .tint(.authPass)
        .disabled(!model.rows.contains { $0.id == selection })
      case .problem(let problem):
        switch problem.action {
        case .unlock:
          Button(autofillText("Unlock")) { Task { await model.start() } }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(.authPass)
        case .showEntries:
          Button(autofillText("ShowEntries")) { Task { await model.showEntries() } }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(.authPass)
        case .openAuthPass:
          Button(autofillText("OpenAuthPass")) {
            openAuthPass()
            model.cancel()
          }
          .keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent)
          .tint(.authPass)
        case .none:
          EmptyView()
        }
      }
    }
    .padding(12)
  }

  private func fill(_ id: EntryRow.ID?) {
    guard let row = model.rows.first(where: { $0.id == id }) else { return }
    Task { await model.pick(row) }
  }
}

private extension EntryRow {
  var title: String { label.isEmpty ? autofillText("Untitled") : label }

  var details: String {
    let parts = [
      id.isPasskey ? autofillText("Passkey") : nil,
      // Say nothing about a hidden one, above all not that there is none.
      isUsernameHidden ? nil : username.isEmpty ? autofillText("NoUserName") : username,
      // Two databases can hold entries that look the same otherwise.
      database,
    ]
    return parts.compactMap { $0 }.joined(separator: " — ")
  }
}

private struct EntryView: View {
  let row: EntryRow
  let isSelected: Bool

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: row.id.isPasskey ? "person.badge.key.fill" : "key.fill")
        // The color of the text can be read on every selection color.
        .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.authPassIcon))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(row.title)
        Text(verbatim: row.details)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
    .padding(.vertical, 2)
  }
}

/// Behind the Touch ID prompt, which names neither the site nor the account.
struct WorkingView: View {
  let title: String
  let account: String?
  /// What takes so long.
  var note: String?
  let appIcon: NSImage

  var body: some View {
    VStack(spacing: 8) {
      AppIcon(image: appIcon, size: 64)
      Title(text: title)
      if let account = account.map(displayName), !account.isEmpty {
        Text(verbatim: account)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      ProgressView()
        .controlSize(.small)
        .padding(.top, 8)
      if let note {
        Text(verbatim: note)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct Title: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .font(.headline)
      .lineLimit(1)
      // The end of an address says whose site it is.
      .truncationMode(.head)
  }
}

struct ProblemView: View {
  let title: String
  let message: String
  let appIcon: NSImage

  var body: some View {
    VStack(spacing: 8) {
      AppIcon(image: appIcon, size: 64)
      Text(title).font(.headline)
      Text(message)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct AppIcon: View {
  let image: NSImage
  let size: CGFloat

  var body: some View {
    Image(nsImage: image)
      .resizable()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

extension Color {
  /// For buttons: the primary color in lib/theme.dart. macOS writes in white on
  /// it, so it is AuthPassTheme.logoColor in dark mode.
  static let authPass = authPass(0x4A52AE, dark: 0x626BC6)

  /// The primary color in lib/theme.dart.
  fileprivate static let authPassIcon = authPass(0x4A52AE, dark: 0xB4BBFB)

  private static func authPass(_ light: Int, dark: Int) -> Color {
    Color(
      nsColor: NSColor(name: nil) { appearance in
        let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        return NSColor(
          srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
          blue: CGFloat(value & 0xFF) / 255, alpha: 1)
      })
  }
}
