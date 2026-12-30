import Cocoa
import CryptoKit

// The signed Runner supplies both the helper and the extension's public key.
// The folder picker grants access for this operation only.
struct ChromeHost {
    let helper: URL
    let origin: String
    static let name = "app.authpass.demo"
    static let firefoxID = "autofill@authpass.app"

    init(bundle: URL) throws {
        let contents = bundle.appendingPathComponent("Contents")
        helper = contents.appendingPathComponent("Helpers/S1Bridge.app/Contents/MacOS/authpass-bridge")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let key = try Data(contentsOf: contents.appendingPathComponent("Resources/extension.der"))
        let alphabet = Array("abcdefghijklmnop")
        let id = SHA256.hash(data: key).prefix(16).flatMap {
            [alphabet[Int($0 >> 4)], alphabet[Int($0 & 15)]]
        }
        origin = "chrome-extension://" + String(id) + "/"
    }

    enum Browser: String {
        case chrome, edge, brave, firefox

        var bundleID: String {
            switch self {
            case .chrome: return "com.google.Chrome"
            case .edge: return "com.microsoft.edgemac"
            case .brave: return "com.brave.Browser"
            case .firefox: return "org.mozilla.firefox"
            }
        }

        // On macOS Brave uses Chrome's native messaging directory. Preserve
        // the existing bookmark and never use that grant for Edge.
        var bookmarkKey: String {
            switch self {
            case .firefox: return "firefoxHostFolderBookmark"
            case .edge: return "edgeHostFolderBookmark"
            case .chrome, .brave: return "chromeHostFolderBookmark"
            }
        }

        func destination(home: URL) -> Destination {
            switch self {
            case .firefox: return .firefox(home: home)
            case .edge: return .edge(home: home)
            case .chrome, .brave: return .chrome(home: home)
            }
        }
    }

    enum Destination {
        case demo(beside: URL)
        case chrome(home: URL)
        case edge(home: URL)
        case firefox(home: URL)

        var firefox: Bool {
            if case .firefox = self { return true }
            return false
        }

        var folder: URL {
            switch self {
            case .demo(let root):
                return root.appendingPathComponent("demo-profile/NativeMessagingHosts", isDirectory: true)
            case .chrome(let home):
                return home.appendingPathComponent(
                    "Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true)
            case .edge(let home):
                return home.appendingPathComponent(
                    "Library/Application Support/Microsoft Edge/NativeMessagingHosts", isDirectory: true)
            case .firefox(let home):
                return home.appendingPathComponent(
                    "Library/Application Support/Mozilla/NativeMessagingHosts", isDirectory: true)
            }
        }
    }

    // A stale file belongs to another copy of AuthPass. A blocked one is
    // not ours to replace, whatever the person confirms.
    enum Status: String {
        case missing, installed, stale, blocked
    }

    // Read only. Never write here, the app checks this at launch.
    func status(in destination: Destination) -> Status {
        let folder = destination.folder
        let target = folder.appendingPathComponent(Self.name + ".json")
        // Ask the volume itself about case aliases and dangling symlinks.
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        } catch CocoaError.fileReadNoSuchFile {
            return .missing
        } catch {
            return .blocked
        }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: target),
              let previous = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              previous["name"] as? String == Self.name,
              previous["type"] as? String == "stdio",
              let path = previous["path"] as? String else { return .blocked }
        if destination.firefox {
            guard previous.count == 5, previous["description"] is String,
                  previous["allowed_extensions"] as? [String] == [Self.firefoxID] else { return .blocked }
        } else {
            guard previous["allowed_origins"] as? [String] == [origin],
                  previous["allowed_extensions"] == nil else { return .blocked }
        }
        return path == helper.path ? .installed : .stale
    }

    func register(in folder: URL, destination: Destination, remove: Bool) throws {
        let expected = destination.folder.path
        guard folder.path == expected, folder.resolvingSymlinksInPath().path == expected,
              try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let target = folder.appendingPathComponent(Self.name + ".json")
        let manifest: [String: Any] = [
            "name": Self.name, "description": "AuthPass browser autofill", "type": "stdio",
            "path": helper.path,
            (destination.firefox ? "allowed_extensions" : "allowed_origins"): [destination.firefox ? Self.firefoxID : origin]
        ]
        let current = status(in: destination)
        guard current != .blocked, !remove || current != .stale else {
            throw CocoaError(.fileWriteFileExists)
        }
        if remove {
            if current != .missing { try FileManager.default.removeItem(at: target) }
        } else {
            let bytes = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
            try bytes.write(to: target, options: current == .missing ? .withoutOverwriting : .atomic)
        }
    }

    // Save the folder the person confirmed so later updates and removal
    // reuse that grant instead of showing the picker again.
    private static func saveBookmark(for folder: URL, browser: Browser) {
        guard let data = try? folder.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return }
        UserDefaults.standard.set(data, forKey: browser.bookmarkKey)
    }

    // The caller must stop accessing the returned folder.
    private static func savedFolder(_ browser: Browser) -> (folder: URL, destination: Destination)? {
        var stale = false
        guard let home = accountHome(),
              let data = UserDefaults.standard.data(forKey: browser.bookmarkKey),
              let folder = try? URL(
                resolvingBookmarkData: data, options: .withSecurityScope,
                relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale else { return nil }
#if AUTHPASS_CHROME_RELEASE
        let destinations = [browser.destination(home: home)]
#else
        let destinations = browser == .firefox ? [browser.destination(home: home)] : [
            Destination.demo(beside: Bundle.main.bundleURL.deletingLastPathComponent()),
            browser.destination(home: home)
        ]
#endif
        guard let destination = destinations.first(where: { $0.folder.path == folder.path }),
              folder.startAccessingSecurityScopedResource() else { return nil }
        return (folder, destination)
    }

    // Without a confirmed folder the sandbox hides any existing file, so
    // report it as missing. Registering then shows the picker.
    static func status(_ browser: Browser) -> Status {
        guard let (folder, destination) = savedFolder(browser) else { return .missing }
        defer { folder.stopAccessingSecurityScopedResource() }
        guard let host = try? ChromeHost(bundle: Bundle.main.bundleURL) else { return .blocked }
        return host.status(in: destination)
    }

    // Reuse the confirmed folder when possible. Only a request from the
    // person may call this, because it can open the folder picker. The
    // first registration returns "folder" instead, so the app can explain
    // the picker before asking again with explained set.
    static func update(_ browser: Browser, remove: Bool, repair: Bool = false, explained: Bool = false) -> String {
        guard let (folder, destination) = savedFolder(browser) else {
#if AUTHPASS_CHROME_RELEASE
            if !remove, !repair, !explained { return "folder" }
#endif
            return chooseFolder(browser, remove: remove, repair: repair)
        }
        defer { folder.stopAccessingSecurityScopedResource() }
        return apply(in: folder, destination: destination, browser: browser, remove: remove, repair: repair)
    }

    private static func apply(in folder: URL, destination: Destination, browser: Browser, remove: Bool, repair: Bool) -> String {
        do {
            let host = try ChromeHost(bundle: Bundle.main.bundleURL)
            // Ask before taking over another copy's registration.
            if !remove, !repair, folder.path == destination.folder.path, host.status(in: destination) == .stale {
                return Status.stale.rawValue
            }
            try host.register(in: folder, destination: destination, remove: remove)
        } catch {
            return "failed"
        }
#if !AUTHPASS_CHROME_RELEASE
        // Test kits offer two locations. Ask again after a removal.
        if remove { UserDefaults.standard.removeObject(forKey: browser.bookmarkKey) }
#endif
        return remove ? "removed" : "installed"
    }

    // Open the pairing page in the selected browser, independent of the default.
    static func openGuide(_ browser: Browser) -> Bool {
#if AUTHPASS_CHROME_RELEASE
        let guide = browser == .firefox ? "firefox-autofill" : "chrome-autofill"
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID),
              let page = URL(string: "https://authpass.app/docs/\(guide)/") else { return false }
        NSWorkspace.shared.open([page], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
#endif
        return true
    }

    // The sandbox redirects NSHomeDirectory to the app container. Use the
    // account's actual home to constrain the picker, never to grant access.
    private static func accountHome() -> URL? {
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 16384)
        return buffer.withUnsafeMutableBufferPointer { bytes in
            guard getpwuid_r(getuid(), &entry, bytes.baseAddress, bytes.count, &result) == 0,
                  result != nil, let directory = entry.pw_dir else { return nil }
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
    }

    private static func chooseFolder(_ browser: Browser, remove: Bool, repair: Bool) -> String {
#if AUTHPASS_CHROME_RELEASE
        guard let home = accountHome() else { return "failed" }
        let destination = browser.destination(home: home)
        let message = remove
            ? "Click Remove registration to continue."
            : "Click Register helper to continue."
#else
        var destination = Destination.demo(beside: Bundle.main.bundleURL.deletingLastPathComponent())
        var message = "Select the test profile’s NativeMessagingHosts folder."
#if !P24_SMOKE
        let alert = NSAlert()
        alert.messageText = remove ? "Where should AuthPass remove the helper?" : "Which profile do you want to connect?"
        alert.informativeText = remove
            ? "Removing the helper affects every profile that uses this registration. Disconnect the browser in AuthPass to revoke pairing."
            : "Only a paired profile can request logins. Use the test profile for the sample page."
        alert.addButton(withTitle: "Test profile")
        alert.addButton(withTitle: "Selected browser")
        alert.addButton(withTitle: "Cancel")
        // Firefox has no native messaging directory inside a test profile.
        switch browser == .firefox ? .alertSecondButtonReturn : alert.runModal() {
        case .alertFirstButtonReturn:
            break
        case .alertSecondButtonReturn:
            guard let home = accountHome() else { return "failed" }
            destination = browser.destination(home: home)
            message = "Select the NativeMessagingHosts folder for the selected browser."
        default:
            return "cancelled"
        }
#endif
#endif
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = !remove
        panel.directoryURL = destination.folder
        panel.message = message
        panel.prompt = remove ? "Remove registration" : "Register helper"
        guard panel.runModal() == .OK, let folder = panel.url else { return "cancelled" }
        if folder.path == destination.folder.path { saveBookmark(for: folder, browser: browser) }
        return apply(in: folder, destination: destination, browser: browser, remove: remove, repair: repair)
    }
}
