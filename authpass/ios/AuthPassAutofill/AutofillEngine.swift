import Foundation
import os

#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

/// Boots the headless Dart module and talks to it over a MethodChannel.
///
/// Also compiled into the macOS extension, see macos/add_autofill_target.rb.
///
/// Deliberately not a plugin registration: nothing in the module needs plugins,
/// and plugin pods do not apply to extension targets anyway
/// (flutter/flutter#142136).
final class AutofillEngine {
  static let channelName = "design.codeux.authpass/autofill"

  private let logger = Logger(subsystem: "design.codeux.authpass", category: "autofill")
  private var engine: FlutterEngine?
  private var channel: FlutterMethodChannel?
  /// Calls Dart has not answered yet. An engine that is shut down never does.
  private var pending: [Int: CheckedContinuation<Any?, any Error>] = [:]
  private var nextCall = 0

  #if os(macOS)
  /// App.framework, holding the module's Dart, from inside this extension.
  ///
  /// Flutter would look for it in the containing app, which a sandboxed macOS
  /// extension may not read (flutter/flutter#124755).
  private static func dartBundle() -> Bundle? {
    Bundle(for: AutofillEngine.self).privateFrameworksURL
      .flatMap { Bundle(url: $0.appendingPathComponent("App.framework")) }
  }
  #else
  /// Memory still available to this process, in bytes.
  ///
  /// The credential provider extension gets roughly 120 MB, far less than the
  /// app. This is the number the Phase 0 go/no-go decision rests on.
  static var availableMemory: Int {
    return os_proc_available_memory()
  }

  static func formatBytes(_ bytes: Int) -> String {
    return String(format: "%.1f MB", Double(bytes) / 1024.0 / 1024.0)
  }

  /// AutofillApp.framework, holding the module's Dart.
  ///
  /// It lives in the *host app's* Frameworks, not this bundle's: an appex may
  /// not carry frameworks of its own, and the store rejects one that does. Two
  /// levels up from Runner.app/PlugIns/AuthPassAutofill.appex is Runner.app,
  /// and there is no API that answers "the app containing this extension".
  ///
  /// Returns nil rather than asserting: a nil bundle puts Flutter back on its
  /// default lookup, which is no worse than not having tried.
  private static func dartBundle() -> Bundle? {
    let container = Bundle(for: AutofillEngine.self).bundleURL
    let app = container.deletingLastPathComponent().deletingLastPathComponent()
    return Bundle(url: app.appendingPathComponent("Frameworks/AutofillApp.framework"))
  }
  #endif

  /// Starts the engine if it is not running yet.
  ///
  /// `run` with a nil entrypoint uses `main()` in the module's lib/main.dart,
  /// which installs the channel handler and returns without calling runApp.
  func start() throws {
    guard engine == nil else { return }

    // Explicit, rather than `project: nil`. Flutter's default resolution asks
    // for the loaded bundle with identifier io.flutter.flutter.app, and the
    // host app's App.framework carries that same identifier — so the appex can
    // end up running the *app's* Dart entrypoint, which then dies on the first
    // plugin it expects (device_info) and never registers our channel.
    let project = FlutterDartProject(precompiledDartBundle: Self.dartBundle())
    let engine = FlutterEngine(
      name: "authpass-autofill", project: project, allowHeadlessExecution: true)
    #if os(macOS)
    let running = engine.run(withEntrypoint: nil)
    #else
    let running = engine.run()
    #endif
    guard running else {
      throw AutofillEngineError.startFailed
    }
    self.engine = engine
    self.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: engine.binaryMessenger
    )
    #if os(macOS)
    logger.info("engine started")
    #else
    logger.info("engine started, available memory \(Self.formatBytes(Self.availableMemory))")
    #endif
  }

  func stop() {
    #if os(macOS)
    engine?.shutDownEngine()
    #else
    engine?.destroyContext()
    #endif
    engine = nil
    channel = nil
    let unanswered = pending.values
    pending = [:]
    unanswered.forEach { $0.resume(throwing: AutofillEngineError.notStarted) }
  }

  /// Calls into Dart. Rethrows the Dart side's PlatformException codes as
  /// `AutofillEngineError.dart`.
  @MainActor
  func invoke(_ method: String, _ arguments: Any? = nil) async throws -> Any? {
    guard let channel = channel else {
      throw AutofillEngineError.notStarted
    }
    return try await withCheckedThrowingContinuation { continuation in
      let call = nextCall
      nextCall += 1
      pending[call] = continuation
      channel.invokeMethod(method, arguments: arguments) { [weak self] result in
        // Gone if the engine was stopped meanwhile.
        guard let continuation = self?.pending.removeValue(forKey: call) else { return }
        if let error = result as? FlutterError {
          continuation.resume(
            throwing: AutofillEngineError.dart(
              code: error.code,
              message: error.message
            ))
        } else if (result as AnyObject) === FlutterMethodNotImplemented {
          continuation.resume(throwing: AutofillEngineError.notImplemented(method))
        } else {
          continuation.resume(returning: result)
        }
      }
    }
  }
}

enum AutofillEngineError: Error {
  case startFailed
  case notStarted
  case notImplemented(String)
  case dart(code: String, message: String?)
}
