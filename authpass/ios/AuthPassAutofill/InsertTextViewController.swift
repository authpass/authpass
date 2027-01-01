import UIKit
import os

/// Every entry with something to insert, for a text field which nothing is
/// known about.
///
/// The system doesn't say which website or app asks, so nothing can be matched
/// or ranked. The user searches for the entry, and then chooses what to insert.
/// No password is fetched until that is done.
final class InsertTextViewController: AutofillList, UISearchResultsUpdating {
  private let attempt: AutofillOutcomes.Attempt
  private let engine: AutofillEngine
  private let onInsert: (String) -> Void
  private let onCancel: () -> Void

  private var entries: [CredentialListViewController.Match] = []
  private var message: String?
  /// The button below the message, which asks for Face ID again.
  private var retry: String?
  private var query = ""
  /// Cancelled or answered. Nothing may happen after that.
  private var isFinished = false
  private var work: Task<Void, Never>?
  /// The screen can appear more than once.
  private var hasStarted = false
  /// Nothing can be searched or chosen while the vaults are being opened.
  private var isOpening = false
  /// A second tap must not open an entry twice.
  private var isChoosing = false

  private let logger = Logger(
    subsystem: "design.codeux.authpass", category: "autofill")

  init(
    attempt: AutofillOutcomes.Attempt,
    engine: AutofillEngine,
    onInsert: @escaping (String) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.attempt = attempt
    self.engine = engine
    self.onInsert = onInsert
    self.onCancel = onCancel
    super.init()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.cancel() })
    navigationItem.backButtonDisplayMode = .minimal
    definesPresentationContext = true
    tableView.keyboardDismissMode = .onDrag
    tableView.tableHeaderView = AutofillHeader(
      keyHeight: 44, caption: autofillText("AutoFill"), title: autofillText("ChooseEntry"))
  }

  /// Not earlier: iOS can refuse Face ID while this screen is not visible yet.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !hasStarted else { return }
    hasStarted = true
    start()
  }

  private func cancel() {
    guard !isFinished else { return }
    isFinished = true
    work?.cancel()
    onCancel()
  }

  // MARK: - loading

  private func start() {
    work?.cancel()
    isOpening = true
    work = Task {
      do {
        try await open()
        isOpening = false
        // Whatever was typed meanwhile.
        if let search = navigationItem.searchController {
          updateSearchResults(for: search)
        }
      } catch {
        isOpening = false
        show(error)
      }
    }
  }

  /// Asks for Face ID, opens the vaults and shows the entries.
  private func open() async throws {
    let hasVaults = try await AutofillVaultStore.withVaults(
      reason: autofillText("FaceIdInsertReason")
    ) { vaults in
      try engine.start()
      _ = try await engine.invoke(
        "openVaults", ["vaults": vaults.map { $0.channelArguments }])
    }
    guard !isFinished else { return }
    guard hasVaults else {
      attempt.finish(.unavailable)
      return show(message: autofillText("NoVaults"))
    }
    // Not empty if a search failed and the user tries again.
    query = navigationItem.searchController?.searchBar.text ?? ""
    let found = try await find(query)
    guard !isFinished else { return }
    guard !found.isEmpty || !query.isEmpty else {
      attempt.finish(.noMatch)
      return show(message: autofillText("NothingToInsert"))
    }
    show(found)
    addSearch()
  }

  private func find(_ query: String) async throws -> [CredentialListViewController.Match] {
    // Without a limit, as nothing would say that there are more.
    let result = try await engine.invoke(
      "searchEntries", ["query": query, "insertable": true, "limit": Int.max])
    return (result as? [[String: Any]] ?? [])
      .compactMap(CredentialListViewController.Match.init)
  }

  private func addSearch() {
    guard navigationItem.searchController == nil else { return }
    let search = UISearchController(searchResultsController: nil)
    search.searchResultsUpdater = self
    search.obscuresBackgroundDuringPresentation = false
    search.searchBar.placeholder = autofillText("Search")
    search.searchBar.autocapitalizationType = .none
    search.searchBar.autocorrectionType = .no
    navigationItem.hidesSearchBarWhenScrolling = false
    navigationItem.preferredSearchBarPlacement = .stacked
    navigationItem.searchController = search
  }

  func updateSearchResults(for searchController: UISearchController) {
    let text = searchController.searchBar.text ?? ""
    // Also called when the keyboard opens or closes.
    guard text != query, !isOpening, !isFinished else { return }
    query = text
    work?.cancel()
    work = Task {
      do {
        let found = try await find(text)
        // Something else was typed meanwhile.
        guard !Task.isCancelled else { return }
        show(found)
      } catch {
        guard !Task.isCancelled else { return }
        show(error)
      }
    }
  }

  private func show(_ found: [CredentialListViewController.Match]) {
    entries = found
    message = found.isEmpty ? autofillText("NothingFound") : nil
    retry = nil
    tableView.reloadData()
  }

  private func show(message: String, retry: String? = nil) {
    entries = []
    self.message = message
    self.retry = retry
    tableView.reloadData()
  }

  private func show(_ error: Error) {
    guard !isFinished else { return }
    switch error {
    case AutofillVaultStore.StoreError.cancelled:
      attempt.finish(.cancelled)
      show(message: autofillText("LockedEntries"), retry: autofillText("Unlock"))
    case let AutofillVaultStore.StoreError.notRecognized(biometry):
      attempt.finish(.cancelled)
      show(
        message: autofillText("NotRecognized", ["biometry": biometry]),
        retry: autofillText("TryAgain"))
    case let error as AutofillVaultStore.StoreError where error.explanation != nil:
      attempt.finish(.unavailable)
      show(message: error.explanation!)
    default:
      attempt.finish(.failed)
      // Only the kind of error: a message could name a vault.
      let kind = error as NSError
      logger.error(
        "AutoFill lookup failed: \(kind.domain, privacy: .public) \(kind.code, privacy: .public)")
      show(message: autofillText("VaultsNotRead"), retry: autofillText("TryAgain"))
    }
  }

  // MARK: - table

  override func numberOfSections(in tableView: UITableView) -> Int {
    // The button is apart from the message.
    message != nil && retry != nil ? 2 : 1
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    message == nil ? entries.count : 1
  }

  override func tableView(
    _ tableView: UITableView, cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    if let message {
      return cell(indexPath.section == 0 ? .message(message) : .button(retry ?? ""), at: indexPath)
    }
    let entry = entries[indexPath.row]
    // Without a website to tell them apart, the title comes first.
    return cell(
      .choice(
        entry.title,
        detail: [entry.username, entry.fileName]
          .compactMap { $0?.isEmpty == false ? $0 : nil }
          .joined(separator: " · "),
        symbol: "key.fill"),
      at: indexPath)
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard !isOpening, !isChoosing, !isFinished else { return }
    if message != nil {
      guard indexPath.section == 1 else { return }
      return start()
    }
    guard indexPath.row < entries.count else { return }
    choose(entries[indexPath.row])
  }

  private func choose(_ entry: CredentialListViewController.Match) {
    isChoosing = true
    Task {
      defer { isChoosing = false }
      let answer =
        try? await engine.invoke(
          "insertableFields", ["fileUuid": entry.fileUuid, "uuid": entry.uuid]) as? [String: Any]
      guard !isFinished else { return }
      let names = answer?["fields"] as? [String] ?? []
      if names.isEmpty {
        couldNotRead()
      }
      let fields = InsertFieldViewController(
        title: entry.title, username: answer?["username"] as? String,
        fields: names.compactMap(InsertFieldViewController.Field.init),
        onChoose: { try await self.insert($0, of: entry) },
        onCancel: { self.cancel() })
      navigationController?.pushViewController(fields, animated: true)
    }
  }

  /// The next screen says so, and leads back to the list.
  private func couldNotRead() {
    attempt.finish(.failed)
    logger.error("AutoFill could not read entry")
  }

  // MARK: - inserting

  /// Inserts one field, which closes this window.
  // AutoFill rule: insert-text
  private func insert(
    _ field: InsertFieldViewController.Field, of entry: CredentialListViewController.Match
  ) async throws {
    let answer =
      try? await engine.invoke(
        "textToInsert",
        ["fileUuid": entry.fileUuid, "uuid": entry.uuid, "field": field.rawValue])
      as? [String: Any]
    guard !isFinished else { return }
    guard let text = answer?["text"] as? String, !text.isEmpty else {
      couldNotRead()
      throw AutofillEngineError.dart(code: "FAILED", message: "no text")
    }
    isFinished = true
    onInsert(text)
    switch field {
    case .username: attempt.finish(.submitted)
    case .password: attempt.finish(.password)
    case .code: attempt.finish(.code)
    }
  }
}

extension CredentialListViewController.Match {
  fileprivate var title: String {
    label?.isEmpty == false ? label! : autofillText("Untitled")
  }
}

/// What one entry has to insert.
final class InsertFieldViewController: AutofillList {
  /// The names of `_InsertableField` in autofill_module.
  enum Field: String {
    case username, password, code
  }

  private let entry: String
  private let username: String?
  private let fields: [Field]
  private let onChoose: (Field) async throws -> Void
  private let onCancel: () -> Void
  /// Shows a message instead of the fields.
  private var failed: Bool
  /// A second tap must not insert anything else.
  private var isInserting = false

  init(
    title entry: String, username: String?, fields: [Field],
    onChoose: @escaping (Field) async throws -> Void, onCancel: @escaping () -> Void
  ) {
    self.entry = entry
    self.username = username
    self.fields = fields
    self.failed = fields.isEmpty
    self.onChoose = onChoose
    self.onCancel = onCancel
    super.init()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    // The button to go back is on the left.
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.onCancel() })
    tableView.tableHeaderView = AutofillHeader(
      keyHeight: 44, caption: autofillText("InsertFrom"), title: entry)
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    failed ? 1 : fields.count
  }

  override func tableView(
    _ tableView: UITableView, cellForRowAt indexPath: IndexPath
  ) -> UITableViewCell {
    if failed {
      return cell(.message(autofillText("EntryNotRead")), at: indexPath)
    }
    let row: Row =
      switch fields[indexPath.row] {
      case .username:
        .choice(autofillText("UserName"), detail: username, symbol: "person.fill")
      case .password:
        .choice(autofillText("Password"), detail: nil, symbol: "key.fill")
      case .code:
        .choice(autofillText("Code"), detail: nil, symbol: "clock.fill")
      }
    return cell(row, at: indexPath)
  }

  /// AuthPass cannot protect from a fake website here, so the user has to look.
  override func tableView(
    _ tableView: UITableView, viewForFooterInSection section: Int
  ) -> UIView? {
    failed ? nil : Self.small(autofillText("InsertHint"))
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard !isInserting, !failed, indexPath.row < fields.count else { return }
    isInserting = true
    let field = fields[indexPath.row]
    Task {
      defer { isInserting = false }
      do {
        try await onChoose(field)
      } catch {
        failed = true
        tableView.reloadData()
      }
    }
  }
}
