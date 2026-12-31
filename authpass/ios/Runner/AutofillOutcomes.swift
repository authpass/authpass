import Darwin
import Foundation

/// Shared by the app and the extension. No credential, service, timestamp or
/// per-request identifier is stored. The app alone creates the counter file.
struct AutofillOutcomes {
  enum Outcome: String, CaseIterable {
    case submitted, cancelled, unavailable, noMatch, failed
    case password = "passwordFill.submitted"
    case code = "codeFill.submitted"
    case assertion = "passkeySign.submitted"
    case registration = "passkeyCreate.submitted"
    case registrationCancelled = "passkeyCreate.cancelled"
    case registrationUnavailable = "passkeyCreate.unavailable"
    case registrationFailed = "passkeyCreate.failed"
  }

  /// A failure screen also has a Cancel button. Count the first outcome only.
  @MainActor
  final class Attempt {
    private var finished = false
    private let record: (Outcome) -> Void

    init(record: @escaping (Outcome) -> Void = { AutofillOutcomes.shared?.record($0) }) {
      self.record = record
    }

    func finish(_ outcome: Outcome) {
      guard !finished else { return }
      finished = true
      record(outcome)
    }
  }

  // Only released builds count. The debug app has an app group of its own.
  static func canUseSharedCache(_ bundleID: String?) -> Bool {
    bundleID == "design.codeux.authpass" ||
      bundleID == "design.codeux.authpass.autofill" ||
      bundleID == "design.codeux.authpass.ios" ||
      bundleID == "design.codeux.authpass.ios.autofill"
  }

  static var shared: Self? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup") as? String,
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return shared(in: container)
  }

  static func shared(in container: URL) -> Self? {
    guard canUseSharedCache(Bundle.main.bundleIdentifier),
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
      !build.isEmpty
    else { return nil }
    return Self(file: container.appendingPathComponent("Library/Caches/autofill-outcomes.json"),
                build: build)
  }

  let file: URL
  let build: String

  private struct Counts: Codable {
    let build: String
    var totals: [String: UInt8] = [:]
  }

  /// Best effort. If the other process is suspended with a lock, drop this
  /// observation instead of blocking AutoFill. Unlink on opt-out also revokes
  /// an open file descriptor: an in-flight writer cannot recreate the path.
  private func modify(create: Bool, _ change: (inout Counts) -> Void) -> Bool {
    let flags = O_RDWR | O_NOFOLLOW | (create ? O_CREAT : 0)
    let fd = open(file.path, flags, S_IRUSR | S_IWUSR)
    guard fd >= 0 else { return false }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
    do {
      let data = try handle.read(upToCount: 1024) ?? Data()
      let stored = try? JSONDecoder().decode(Counts.self, from: data)
      var counts: Counts
      if let stored, stored.build == build {
        counts = stored
      } else {
        guard create else { return false }
        counts = Counts(build: build)
      }
      change(&counts)
      let encoded = try JSONEncoder().encode(counts)
      try handle.seek(toOffset: 0)
      try handle.write(contentsOf: encoded)
      try handle.truncate(atOffset: UInt64(encoded.count))
      return true
    } catch {
      return false
    }
  }

  func record(_ outcome: Outcome) {
    _ = modify(create: false) { counts in
      func increment(_ key: Outcome) {
        let value = counts.totals[key.rawValue, default: 0]
        if value < UInt8.max {
          counts.totals[key.rawValue] = value + 1
        }
      }
      increment(outcome)
      // Keep the historical handoff total alongside its breakdown.
      if outcome == .password || outcome == .code || outcome == .assertion {
        increment(.submitted)
      }
    }
  }

  /// The app drains at launch/resume. Never attribute old counts to a new build.
  func collect(enabled: Bool) -> [String: Int] {
    guard enabled else {
      _ = unlink(file.path)
      return [:]
    }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    var result: [String: Int] = [:]
    let saved = modify(create: true) { counts in
      for outcome in Outcome.allCases {
        if let count = counts.totals[outcome.rawValue], count > 0 {
          result[outcome.rawValue] = Int(count)
        }
      }
      counts.totals.removeAll()
    }
    return saved ? result : [:]
  }
}
