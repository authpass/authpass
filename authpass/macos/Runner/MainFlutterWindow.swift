import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Wide enough for all three columns, see `Breakpoints` in `theme.dart`.
  private static let defaultContentSize = NSSize(width: 1280, height: 760)
  private static let smallestContentSize = NSSize(width: 400, height: 500)
  private static let savedFrameName = "MainWindow"

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    self.contentViewController = flutterViewController
    restoreOrChooseFrame()

    RegisterGeneratedPlugins(registry: flutterViewController)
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
