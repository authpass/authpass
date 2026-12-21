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
            NSLog("S1 installer failed (%ld)", (error as NSError).code)
        }
        result(nil)
    }
}

private func install() throws {
    let args = CommandLine.arguments
    guard let index = args.firstIndex(where: { $0 == "--install" || $0 == "--restore" }),
          index + 1 < args.count, args[index + 1].hasPrefix("/") else { return }
    let expected = URL(fileURLWithPath: args[index + 1], isDirectory: true).standardizedFileURL
    guard expected.lastPathComponent == "NativeMessagingHosts",
          expected.deletingLastPathComponent().lastPathComponent == "S1 Chrome" else {
        NSLog("S1 unexpected folder")
        return
    }
    let helper = Bundle.main.bundleURL.appendingPathComponent(
        "Contents/Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge")
    guard FileManager.default.isExecutableFile(atPath: helper.path) else {
        NSLog("S1 missing helper")
        return
    }
    let defaults = UserDefaults.standard
    let key = "S1Folder:" + expected.path
    if args[index] == "--restore", let bookmark = defaults.data(forKey: key) {
        do {
            try register(bookmark, expected: expected, helper: helper)
            return
        } catch {
            NSLog("S1 folder access needs renewal (%ld)", (error as NSError).code)
        }
    }

    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.directoryURL = expected
    panel.message = "Select the S1 Chrome test profile’s NativeMessagingHosts folder"
    NSApp.activate(ignoringOtherApps: true)
    NSLog("S1 requesting folder access")
    guard panel.runModal() == .OK, let url = panel.url,
          url.standardizedFileURL.path == expected.path else {
        NSLog("S1 cancelled or unexpected folder")
        return
    }
    let bookmark = try url.bookmarkData(options: .withSecurityScope)
    try register(bookmark, expected: expected, helper: helper)
    defaults.set(bookmark, forKey: key)
}

private func register(_ bookmark: Data, expected: URL, helper: URL) throws {
    var stale = false
    let folder = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                         relativeTo: nil, bookmarkDataIsStale: &stale)
    guard !stale, folder.standardizedFileURL.path == expected.path,
          folder.startAccessingSecurityScopedResource() else {
        throw CocoaError(.fileWriteNoPermission)
    }
    defer { folder.stopAccessingSecurityScopedResource() }
    let host = "app.authpass.s1"
    let manifest: [String: Any] = [
        "name": host, "description": "AuthPass S1 ping", "type": "stdio",
        "path": helper.path,
        "allowed_origins": ["chrome-extension://hemoldkfafeobimnghkipdlfgbkpnpcj/"]
    ]
    let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
    try data.write(to: folder.appendingPathComponent(host + ".json"), options: .atomic)
    NSLog("S1 installed %@", helper.path)
}
