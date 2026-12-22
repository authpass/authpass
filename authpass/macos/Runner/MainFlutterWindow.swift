import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var autoLock: WindowAutoLock?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    autoLock = WindowAutoLock(window: self, messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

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
}

/// Dormant until the main app installs its Dart handler.
private final class WindowAutoLock {
  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel
  private var cover: NSView?
  private var generation = 0
  private var sleeping = false
  var isCovered: Bool { cover != nil }

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(name: "app.authpass/auto_lock", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "start":
        self.stop()
        self.start()
      case "stop":
        self.stop()
      default:
        return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
  }

  private func start() {
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(self, selector: #selector(lock), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    workspace.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
    workspace.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(check), name: NSApplication.willBecomeActiveNotification, object: nil)
    // Best effort only. This distributed notification is undocumented.
    // Never use a distributed notification to authorize an unlock.
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(lock), name: Notification.Name("com.apple.screenIsLocked"),
      object: nil, suspensionBehavior: .deliverImmediately)
  }

  private func stop() {
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    generation += 1
    sleeping = false
    cover?.removeFromSuperview()
    cover = nil
  }

  @objc private func lock(_ note: Notification) { shield("lock") }
  @objc private func check(_ note: Notification) { shield("check") }

  @objc private func sleep(_ note: Notification) {
    sleeping = true
    shield("sleep")
  }

  @objc private func wake(_ note: Notification) {
    let missedSleep = !sleeping
    sleeping = false
    shield(missedSleep ? "sleep" : "check")
  }

  private func shield(_ method: String) {
    generation += 1
    let token = generation
    if cover == nil, let root = window?.contentView {
      let view = NSView(frame: root.bounds)
      view.autoresizingMask = [.width, .height]
      view.wantsLayer = true
      view.layer?.backgroundColor = NSColor.black.cgColor
      root.addSubview(view)
      cover = view
    }
    channel.invokeMethod(method, arguments: nil) { [weak self] reply in
      guard reply as? Bool == true else { return }
      DispatchQueue.main.async {
        guard let self = self, self.generation == token, !self.sleeping else { return }
        self.cover?.removeFromSuperview()
        self.cover = nil
      }
    }
  }
}
