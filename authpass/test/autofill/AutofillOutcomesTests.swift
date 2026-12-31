import Foundation

/// A host-side test using an isolated cache, without a simulator or vault.
@main
struct AutofillOutcomesTests {
  @MainActor
  static func main() throws {
    precondition(AutofillOutcomes.canUseSharedCache("design.codeux.authpass.ios"))
    precondition(AutofillOutcomes.canUseSharedCache("design.codeux.authpass.ios.autofill"))
    precondition(!AutofillOutcomes.canUseSharedCache("design.codeux.authpass.ios.debug"))
    precondition(!AutofillOutcomes.canUseSharedCache("design.codeux.authpass.ios.debug.autofill"))
    precondition(!AutofillOutcomes.canUseSharedCache(nil))
    precondition(AutofillOutcomes.canUseSharedCache("design.codeux.authpass"))
    precondition(AutofillOutcomes.canUseSharedCache("design.codeux.authpass.autofill"))
    precondition(!AutofillOutcomes.canUseSharedCache("design.codeux.authpass.debug.autofill"))

    let file = URL(fileURLWithPath: CommandLine.arguments[1])
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }

    let app = AutofillOutcomes(file: file, build: "1")
    let provider = AutofillOutcomes(file: file, build: "1")
    provider.record(.submitted)
    precondition(!FileManager.default.fileExists(atPath: file.path))
    precondition(app.collect(enabled: true).isEmpty)

    let attempt = AutofillOutcomes.Attempt(record: provider.record)
    attempt.finish(.noMatch)
    attempt.finish(.cancelled)
    provider.record(.submitted)
    provider.record(.submitted)
    precondition(app.collect(enabled: true) == ["noMatch": 1, "submitted": 2])
    provider.record(.password)
    provider.record(.code)
    provider.record(.assertion)
    provider.record(.registration)
    provider.record(.registrationCancelled)
    precondition(app.collect(enabled: true) == [
      "submitted": 3, "passwordFill.submitted": 1, "codeFill.submitted": 1,
      "passkeySign.submitted": 1,
      "passkeyCreate.submitted": 1, "passkeyCreate.cancelled": 1,
    ])
    precondition(app.collect(enabled: true).isEmpty)

    for _ in 1...260 {
      provider.record(.failed)
    }
    precondition(app.collect(enabled: true) == ["failed": 255])

    provider.record(.unavailable)
    precondition(app.collect(enabled: false).isEmpty)
    provider.record(.cancelled)
    precondition(!FileManager.default.fileExists(atPath: file.path))
    precondition(app.collect(enabled: true).isEmpty)

    provider.record(.submitted)
    let upgrade = AutofillOutcomes(file: file, build: "2")
    precondition(upgrade.collect(enabled: true).isEmpty)
    provider.record(.failed)
    precondition(upgrade.collect(enabled: true).isEmpty)

    try Data("invalid".utf8).write(to: file)
    upgrade.record(.submitted)
    precondition(upgrade.collect(enabled: true).isEmpty)
    upgrade.record(.cancelled)
    precondition(upgrade.collect(enabled: true) == ["cancelled": 1])
  }
}
