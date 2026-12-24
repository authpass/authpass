import SwiftUI

struct AutofillSheet: View {
  @ObservedObject var model: AutofillSheetModel
  let appIcon: NSImage
  let openAuthPass: () -> Void

  @State private var selection: EntryID?

  var body: some View {
    VStack(spacing: 0) {
      switch model.content {
      case .working:
        ProgressView()
          .controlSize(.small)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      case .problem(let problem):
        ProblemView(problem: problem, appIcon: appIcon)
      case .entries:
        entries
      }
      Divider()
      buttons
    }
    .frame(minWidth: 420, minHeight: 320)
    .task { await model.start() }
  }

  private var entries: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        AppIcon(image: appIcon, size: 28)
        Text(model.requester.name.map { "Passwords for \($0)" } ?? "Passwords")
          .font(.headline)
          .lineLimit(1)
          .truncationMode(.head)
      }
      TextField("Search all entries", text: $model.searchText)
        .textFieldStyle(.roundedBorder)
        .onChange(of: model.searchText) {
          Task { await model.search() }
        }
      if model.rows.isEmpty {
        Text(model.searchText.isEmpty ? "No matching entries. You can search for another one." : "Nothing found.")
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        List(model.rows, selection: $selection) { row in
          EntryView(row: row, isSelected: row.id == selection)
        }
        .contextMenu(forSelectionType: EntryID.self) { _ in
        } primaryAction: { ids in
          fill(ids.first)
        }
      }
      if !model.unavailable.isEmpty {
        Text("Open in AuthPass to use again: \(model.unavailable.formatted())")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding([.horizontal, .top], 16)
    .padding(.bottom, 8)
    .alert(
      "Fill somewhere else?",
      isPresented: Binding(
        get: { model.unconfirmed != nil }, set: { if !$0 { model.unconfirmed = nil } }),
      presenting: model.unconfirmed
    ) { row in
      // Destructive, so that Return does not choose it.
      Button("Fill Anyway", role: .destructive) {
        Task { await model.confirm(row) }
      }
      Button("Cancel", role: .cancel) {}
    } message: { row in
      Text("“\(row.label)” is not saved for \(model.requester.name ?? "this app"). Only continue if you trust it with this password.")
    }
  }

  private var buttons: some View {
    HStack {
      Spacer()
      Button("Cancel", role: .cancel) { model.cancel() }
        .keyboardShortcut(.cancelAction)
      switch model.content {
      case .working:
        EmptyView()
      case .entries:
        Button("Fill") { fill(selection) }
          .keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent)
          .tint(.authPass)
          .disabled(!model.rows.contains { $0.id == selection })
      case .problem(let problem):
        switch problem.action {
        case .unlock:
          Button("Unlock") { Task { await model.start() } }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(.authPass)
        case .showEntries:
          Button("Show Entries") { Task { await model.showEntries() } }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(.authPass)
        case .openAuthPass:
          Button("Open AuthPass") {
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

  private func fill(_ id: EntryID?) {
    guard let row = model.rows.first(where: { $0.id == id }) else { return }
    Task { await model.pick(row) }
  }
}

private struct EntryView: View {
  let row: EntryRow
  let isSelected: Bool

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "key.fill")
        // The color of the text can be read on every selection color.
        .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.authPassIcon))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(row.label.isEmpty ? "Untitled" : row.label)
        // Two databases can hold entries that look the same otherwise.
        Text("\(row.username.isEmpty ? "No user name" : row.username) — \(row.database)")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .lineLimit(1)
    .padding(.vertical, 2)
  }
}

private struct ProblemView: View {
  let problem: AutofillProblem
  let appIcon: NSImage

  var body: some View {
    VStack(spacing: 8) {
      AppIcon(image: appIcon, size: 64)
      Text(problem.title).font(.headline)
      Text(problem.message)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .multilineTextAlignment(.center)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct AppIcon: View {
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
  /// AuthPassTheme.primaryColor in lib/theme.dart.
  fileprivate static let authPass = Color(red: 0x62 / 255, green: 0x6b / 255, blue: 0xc6 / 255)

  /// Lighter in dark mode: shade 300 of AuthPassTheme.primarySwatch.
  fileprivate static let authPassIcon = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0x91 / 255, green: 0x97 / 255, blue: 0xd7 / 255, alpha: 1)
        : NSColor(Color.authPass)
    })
}
