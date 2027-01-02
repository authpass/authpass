import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Wide enough for all three columns, see `Breakpoints` in `theme.dart`.
  private static let defaultContentSize = NSSize(width: 1280, height: 760)
  private static let smallestContentSize = NSSize(width: 400, height: 500)
  private static let savedFrameName = "MainWindow"
  private var autoLock: WindowAutoLock?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    self.contentViewController = flutterViewController
    restoreOrChooseFrame()

    RegisterGeneratedPlugins(registry: flutterViewController)
    autoLock = WindowAutoLock(
      window: self, messenger: flutterViewController.engine.binaryMessenger)
    AutofillIdentityChannel.register(with: flutterViewController.engine.binaryMessenger)
    if #available(macOS 15.0, *) {
      PasskeyListener.register(with: flutterViewController.engine.binaryMessenger)
    }
    #if arch(arm64) && (AUTHPASS_CHROME_PREVIEW || AUTHPASS_CHROME_RELEASE)
    if #available(macOS 15.0, *) {
      registerChromePreview(registry: flutterViewController)
    }
    #endif

    super.awakeFromNib()
  }

  /// Nobody may type into or click on what the cover hides.
  override func sendEvent(_ event: NSEvent) {
    if autoLock?.isCovered == true {
      switch event.type {
      case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
        return
      default:
        break
      }
    }
    super.sendEvent(event)
  }

  /// Opens the window as it was left. The first time, only the size is ours
  /// and macOS places the window.
  private func restoreOrChooseFrame() {
    // Otherwise macOS may bring back an older frame after this one is set.
    isRestorable = false
    contentMinSize = Self.smallestContentSize
    if !setFrameUsingName(Self.savedFrameName) {
      var size = frameRect(
        forContentRect: NSRect(origin: .zero, size: Self.defaultContentSize)
      ).size
      if let available = (screen ?? NSScreen.main)?.visibleFrame.size {
        size.width = min(size.width, available.width)
        size.height = min(size.height, available.height)
      }
      setFrame(NSRect(origin: frame.origin, size: size), display: true)
      center()
    }
    // From now on, macOS saves each change.
    setFrameAutosaveName(Self.savedFrameName)
  }
}

/// Tells AuthPass when to lock, see `auto_lock.dart`. Nothing happens here
/// while no vault is open.
private final class WindowAutoLock: NSObject {
  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel
  private var cover: NSView?
  private var generation = 0
  private var sleeping = false

  /// Exists while a vault is open. Otherwise macOS can delay the timer of a
  /// hidden app, and input after that would look as if nothing had happened.
  private var activity: NSObjectProtocol?
  private var watching: Bool { activity != nil }

  var isCovered: Bool { cover != nil }

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(name: "app.authpass/auto_lock", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "watch":
        self?.watch(call.arguments as? Bool == true)
        result(nil)
      case "idle":
        result(Self.idleSeconds)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      self, selector: #selector(lock), name: NSWorkspace.sessionDidResignActiveNotification,
      object: nil)
    workspace.addObserver(
      self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    // Not documented, so sleep and the time without input must do without it.
    // Never take the opposite one as a reason to unlock.
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(lock), name: Notification.Name("com.apple.screenIsLocked"),
      object: nil, suspensionBehavior: .deliverImmediately)
  }

  /// How long ago the last input was in any app, also from another computer
  /// which controls this one.
  private static var idleSeconds: Double {
    // kCGAnyInputEventType, which Swift doesn't have.
    guard let any = CGEventType(rawValue: ~0) else { return 0 }
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
  }

  private func watch(_ open: Bool) {
    if open, activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Lock open vaults in time")
    } else if !open, let current = activity {
      ProcessInfo.processInfo.endActivity(current)
      activity = nil
    }
  }

  @objc private func lock(_ note: Notification) {
    if watching { send("lock") }
  }

  @objc private func sleep(_ note: Notification) {
    sleeping = true
    if watching { send("lock") }
  }

  @objc private func wake(_ note: Notification) {
    let missedSleep = !sleeping
    sleeping = false
    if missedSleep {
      if watching { send("lock") }
    } else if isCovered {
      send("shown")
    }
  }

  /// Covers the window until Flutter has drawn what comes after [method].
  /// While the Mac sleeps, the cover stays.
  private func send(_ method: String) {
    generation += 1
    let current = generation
    if cover == nil, let root = window?.contentView {
      let view = NSView(frame: root.bounds)
      view.autoresizingMask = [.width, .height]
      view.wantsLayer = true
      view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
      root.addSubview(view)
      cover = view
    }
    channel.invokeMethod(method, arguments: nil) { [weak self] _ in
      guard let self, self.generation == current, !self.sleeping else { return }
      self.cover?.removeFromSuperview()
      self.cover = nil
    }
  }
}
