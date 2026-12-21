import Cocoa
import FlutterMacOS

// Dedicated demo Runner. No vault, keychain, analytics or cloud plugins.
func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {
    let messenger = registry.registrar(forPlugin: "ChromeDemo").messenger
    let channel = FlutterMethodChannel(name: "authpass/chrome-demo", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
        if call.method == "activate" {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        } else if call.method == "dismiss" {
            NSApp.hide(nil)
        }
        result(nil)
    }
}
