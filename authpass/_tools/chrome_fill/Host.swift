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

    func register(in folder: URL, remove: Bool) throws {
        let folder = folder.resolvingSymlinksInPath()
        guard folder.lastPathComponent == "NativeMessagingHosts",
              folder.deletingLastPathComponent().lastPathComponent == "demo-profile",
              try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let target = folder.appendingPathComponent(Self.name + ".json")
        let manifest: [String: Any] = [
            "name": Self.name, "description": "AuthPass demo", "type": "stdio",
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
                  previous["allowed_origins"] as? [String] == [origin] else {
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

    static func chooseFolder(remove: Bool) -> String {
        let bundle = Bundle.main.bundleURL
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = bundle.deletingLastPathComponent()
            .appendingPathComponent("demo-profile/NativeMessagingHosts", isDirectory: true)
        panel.message = "Select the demo profile’s NativeMessagingHosts folder to update only app.authpass.demo.json."
        panel.prompt = remove ? "Remove registration" : "Register helper"
        guard panel.runModal() == .OK, let folder = panel.url else { return "cancelled" }
        do {
            try ChromeHost(bundle: bundle).register(in: folder, remove: remove)
            return remove ? "removed" : "installed"
        } catch {
            return "failed"
        }
    }
}
