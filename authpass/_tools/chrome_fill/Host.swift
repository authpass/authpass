import Cocoa
import CryptoKit

// The signed Runner supplies both the helper and the extension's public key.
// The folder picker grants access for this operation only.
struct ChromeHost {
    let helper: URL
    let origin: String
    static let name = "app.authpass.demo"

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

    enum Destination {
        case demo(beside: URL)
        case chrome(home: URL)

        var folder: URL {
            switch self {
            case .demo(let root):
                return root.appendingPathComponent("demo-profile/NativeMessagingHosts", isDirectory: true)
            case .chrome(let home):
                return home.appendingPathComponent(
                    "Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true)
            }
        }
    }

    func register(in folder: URL, destination: Destination, remove: Bool) throws {
        let expected = destination.folder.path
        guard folder.path == expected, folder.resolvingSymlinksInPath().path == expected,
              try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let target = folder.appendingPathComponent(Self.name + ".json")
        let manifest: [String: Any] = [
            "name": Self.name, "description": "AuthPass Chrome autofill", "type": "stdio",
            "path": helper.path, "allowed_origins": [origin]
        ]
        let manager = FileManager.default
        // Ask the volume itself about case aliases and dangling symlinks.
        let attributes: [FileAttributeKey: Any]?
        do {
            attributes = try manager.attributesOfItem(atPath: target.path)
        } catch CocoaError.fileReadNoSuchFile {
            attributes = nil
        }
        if let attributes {
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let previous = try JSONSerialization.jsonObject(with: Data(contentsOf: target))
                    as? [String: Any],
                  previous["name"] as? String == Self.name,
                  previous["allowed_origins"] as? [String] == [origin],
                  previous["type"] as? String == "stdio",
                  let previousPath = previous["path"] as? String,
                  !remove || previousPath == helper.path else {
                throw CocoaError(.fileWriteFileExists)
            }
        }
        if remove {
            if attributes != nil { try manager.removeItem(at: target) }
        } else {
            let bytes = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
            try bytes.write(to: target, options: attributes == nil ? .withoutOverwriting : .atomic)
        }
    }

    private static let bookmarkKey = "chromeHostFolderBookmark"

    // Save the folder the person confirmed so later updates and removal
    // reuse that grant instead of showing the picker again.
    private static func saveBookmark(for folder: URL) {
        guard let data = try? folder.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return }
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    private static func savedFolder(for destination: Destination) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let folder = try? URL(
                resolvingBookmarkData: data, options: .withSecurityScope,
                relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale,
              folder.startAccessingSecurityScopedResource(),
              folder.path == destination.folder.path else { return nil }
        return folder
    }

    private static func manifestState(in folder: URL, bundle: URL) -> String {
        let target = folder.appendingPathComponent(Self.name + ".json")
        guard FileManager.default.fileExists(atPath: target.path) else { return "missing" }
        guard let host = try? ChromeHost(bundle: bundle),
              let previous = try? JSONSerialization.jsonObject(with: Data(contentsOf: target))
                as? [String: Any],
              previous["name"] as? String == Self.name,
              previous["allowed_origins"] as? [String] == [host.origin],
              previous["type"] as? String == "stdio",
              previous["path"] as? String == host.helper.path else { return "stale" }
        return "installed"
    }

    static func status(bundle: URL) -> String {
        #if AUTHPASS_CHROME_RELEASE
        guard let home = accountHome() else { return "missing" }
        let destination = Destination.chrome(home: home)
        guard let folder = savedFolder(for: destination) else { return "missing" }
        defer { folder.stopAccessingSecurityScopedResource() }
        return manifestState(in: folder, bundle: bundle)
        #else
        let destination = Destination.demo(beside: bundle.deletingLastPathComponent())
        return manifestState(in: destination.folder, bundle: bundle)
        #endif
    }

    // Reuse the confirmed folder when possible. A nil result means the
    // caller should fall back to the one-time picker.
    static func registerSilently(remove: Bool) -> String? {
        let bundle = Bundle.main.bundleURL
        #if AUTHPASS_CHROME_RELEASE
        guard let home = accountHome() else { return nil }
        let destination = Destination.chrome(home: home)
        #else
        let destination = Destination.demo(beside: bundle.deletingLastPathComponent())
        #endif
        guard let folder = savedFolder(for: destination) else { return nil }
        defer { folder.stopAccessingSecurityScopedResource() }
        do {
            try ChromeHost(bundle: bundle).register(in: folder, destination: destination, remove: remove)
            return remove ? "removed" : "installed"
        } catch {
            return nil
        }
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

    static func chooseFolder(remove: Bool) -> String {
        let bundle = Bundle.main.bundleURL
#if AUTHPASS_CHROME_RELEASE
        guard let home = accountHome() else { return "failed" }
        let destination = Destination.chrome(home: home)
        let message = remove
            ? "Chrome’s helper file lives in this folder. It is already open here — click Remove registration to delete it for all Chrome profiles of this Mac user. Disconnect Chrome in AuthPass to revoke pairing."
            : "Chrome needs a small file in this folder so it can talk to AuthPass. The right folder is already open here — click Register helper to continue. This is a one-time step for all Chrome profiles of this Mac user, and only a paired profile can request logins."
#else
        var destination = Destination.demo(beside: bundle.deletingLastPathComponent())
        var message = "Select the test profile’s NativeMessagingHosts folder."
#if !P24_SMOKE
        let alert = NSAlert()
        alert.messageText = remove ? "Where should AuthPass remove the helper?" : "Which Chrome do you want to connect?"
        alert.informativeText = remove
            ? "Removing the helper from Google Chrome affects all Chrome profiles for this Mac user. Disconnect Chrome in AuthPass to revoke pairing."
            : "Google Chrome makes the helper available to all Chrome profiles for this Mac user. Only a paired profile can request logins. Use the test profile for the sample page."
        alert.addButton(withTitle: "Test profile")
        alert.addButton(withTitle: "Google Chrome")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            break
        case .alertSecondButtonReturn:
            guard let home = accountHome() else { return "failed" }
            destination = .chrome(home: home)
            message = "Select NativeMessagingHosts in Library/Application Support/Google/Chrome. If missing, create that folder inside Chrome."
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
        do {
            try ChromeHost(bundle: bundle).register(in: folder, destination: destination, remove: remove)
            saveBookmark(for: folder)
            return remove ? "removed" : "installed"
        } catch {
            return "failed"
        }
    }
}
