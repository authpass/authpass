import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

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
    LinkReceiver.register(with: flutterViewController.registrar(forPlugin: "LinkReceiver"))

    super.awakeFromNib()
  }
}
