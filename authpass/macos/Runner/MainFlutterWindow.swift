import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController.init()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    #if arch(arm64) && (AUTHPASS_CHROME_PREVIEW || AUTHPASS_CHROME_RELEASE)
    if #available(macOS 15.0, *) {
      registerChromePreview(registry: flutterViewController)
    }
    #endif

    super.awakeFromNib()
  }
}
