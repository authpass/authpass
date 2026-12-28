import AppKit
import FlutterMacOS

/// The real Touch ID, keychain, files, clock and Dart code behind
/// `AutofillUnlock`, and the one instance all requests of this process share.
@MainActor
enum AutofillSystem {
  /// Fails if this build has no app group.
  static let unlock = Result { try makeUnlock() }

  private static func makeUnlock() throws -> AutofillUnlock {
    let files = try AutofillFiles.shared()
    guard let group = AutofillFiles.appGroup else { throw AutofillProblem.failed }
    let unlock = AutofillUnlock(
      AutofillEnvironment(
        files: files,
        makePresence: { TouchIDPresence(accessGroup: group) },
        makeReader: { EngineReader() },
        now: Moment.now,
        isScreenLocked: isScreenLocked,
        schedule: schedule))
    observeInterruptions(of: unlock)
    return unlock
  }

  private static func schedule(
    _ delay: Duration, _ action: @escaping @MainActor () -> Void
  ) -> () -> Void {
    let task = Task { @MainActor in
      // The continuous clock also counts while the Mac sleeps.
      try await Task.sleep(for: delay, clock: .continuous)
      action()
    }
    return { task.cancel() }
  }

  /// Apple documents neither this key nor the notification below. Sleep and the
  /// unlocked time do not depend on them.
  static func isScreenLocked() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
  }

  private static func observeInterruptions(of unlock: AutofillUnlock) {
    let interrupt: @Sendable (Notification) -> Void = { _ in
      MainActor.assumeIsolated { unlock.interrupt() }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [
      NSWorkspace.willSleepNotification,
      NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      workspace.addObserver(forName: name, object: nil, queue: .main, using: interrupt)
    }
    // The variant with a block would only deliver it once the extension is
    // active again.
    let observer = ScreenLockObserver { unlock.interrupt() }
    screenLockObserver = observer
    DistributedNotificationCenter.default().addObserver(
      observer, selector: #selector(ScreenLockObserver.screenLocked),
      name: Notification.Name("com.apple.screenIsLocked"), object: nil,
      suspensionBehavior: .deliverImmediately)
  }

  private static var screenLockObserver: ScreenLockObserver?

  /// Nil if this build has no app group.
  static func makePresence() -> (any PresenceCheck)? {
    AutofillFiles.appGroup.map { TouchIDPresence(accessGroup: $0) }
  }

  /// The app of AuthPass.app/Contents/PlugIns/AuthPassAutofill.appex.
  static var app: URL {
    Bundle.main.bundleURL
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  }

  static var appIcon: NSImage { NSWorkspace.shared.icon(forFile: app.path) }

  static func openAuthPass() {
    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
  }
}

/// Registered on the main thread, where the notification then arrives.
private final class ScreenLockObserver: NSObject {
  private let action: @MainActor () -> Void

  init(_ action: @escaping @MainActor () -> Void) {
    self.action = action
  }

  @objc func screenLocked() {
    MainActor.assumeIsolated { action() }
  }
}

/// Runs the Dart code of autofill_module. Stopping it frees the memory that
/// held the decrypted databases.
@MainActor
final class EngineReader: VaultReader {
  private let engine = AutofillEngine()

  func start() throws {
    try engine.start()
  }

  func open(_ vaults: [VaultToOpen]) async throws -> Any? {
    try await call(
      "openVaults",
      [
        "vaults": vaults.map {
          [
            "fileUuid": $0.vault.fileUuid,
            "name": $0.vault.name,
            "path": $0.path,
            "transformedKey": FlutterStandardTypedData(bytes: $0.transformedKey),
            "kdfFingerprint": $0.vault.kdfFingerprint,
          ]
        }
      ])
  }

  func call(_ method: String, _ arguments: [String: Any]) async throws -> Any? {
    do {
      return Self.fromDart(try await engine.invoke(method, arguments.mapValues(Self.toDart)))
    } catch AutofillEngineError.dart(let code, _) {
      // Without the message, which may name an entry or a file.
      throw ReaderError(code: code)
    }
  }

  func stop() {
    engine.stop()
  }

  // Flutter has a type of its own for bytes. Nothing outside knows about it.

  private static func toDart(_ value: Any) -> Any {
    switch value {
    case let bytes as Data: return FlutterStandardTypedData(bytes: bytes)
    case let list as [Data]: return list.map { FlutterStandardTypedData(bytes: $0) }
    default: return value
    }
  }

  private static func fromDart(_ answer: Any?) -> Any? {
    switch answer {
    case let bytes as FlutterStandardTypedData: return bytes.data
    case let fields as [String: Any]: return fields.mapValues { fromDart($0) ?? $0 }
    case let list as [Any]: return list.map { fromDart($0) ?? $0 }
    default: return answer
    }
  }
}
