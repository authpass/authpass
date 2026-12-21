import Cocoa
import FlutterMacOS

// S1 links this instead of the generated plugin registrant. No vault plugins.
func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {
    // The test harness also starts the Runner directly from the shell.
    guard ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
    ) else {
        NSLog("S1 requires macOS 15 or later")
        exit(78)
    }
    let messenger = registry.registrar(forPlugin: "S1").messenger
    let channel = FlutterMethodChannel(name: "authpass/s1", binaryMessenger: messenger)
    channel.setMethodCallHandler { _, result in
        do {
            try install()
        } catch {
            NSLog("S1 installer failed: %@", String(describing: error))
        }
        result(nil)
    }
}

private func install() throws {
    let args = CommandLine.arguments
    let defaults = UserDefaults.standard
    let key = "S1Folder"
    let bookmark: Data
    if let index = args.firstIndex(of: "--install"), index + 1 < args.count {
        let expected = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = expected
        panel.message = "Select the S1 Chrome test profile’s NativeMessagingHosts folder"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              url.standardizedFileURL.path == expected.standardizedFileURL.path,
              url.lastPathComponent == "NativeMessagingHosts",
              url.deletingLastPathComponent().lastPathComponent == "S1 Chrome" else {
            NSLog("S1 cancelled or unexpected folder")
            return
        }
        bookmark = try url.bookmarkData(options: .withSecurityScope)
    } else if args.contains("--restore"), let data = defaults.data(forKey: key) {
        bookmark = data
    } else {
        return
    }

    var stale = false
    let folder = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                         relativeTo: nil, bookmarkDataIsStale: &stale)
    guard !stale, folder.startAccessingSecurityScopedResource() else {
        NSLog("S1 folder grant expired, run --install again")
        return
    }
    defer { folder.stopAccessingSecurityScopedResource() }
    let helper = Bundle.main.bundleURL.appendingPathComponent(
        "Contents/Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge")
    guard FileManager.default.isExecutableFile(atPath: helper.path) else {
        NSLog("S1 missing helper")
        return
    }
    let host = "app.authpass.s1"
    let manifest: [String: Any] = [
        "name": host, "description": "AuthPass S1 ping", "type": "stdio",
        "path": helper.path,
        "allowed_origins": ["chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/"]
    ]
    let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
    try data.write(to: folder.appendingPathComponent(host + ".json"), options: .atomic)
    defaults.set(bookmark, forKey: key)
    NSLog("S1 installed %@", helper.path)
}
