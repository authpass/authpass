import Foundation

// Smoke build only. Exercise the same installer in a disposable profile,
// substituting a scratch directory for the interactive folder grant.
@main
struct CheckHost {
    static func main() throws {
        let args = CommandLine.arguments
        let bundle = URL(fileURLWithPath: args[1], isDirectory: true)
        let profile = URL(fileURLWithPath: args[2], isDirectory: true)
        precondition(profile.lastPathComponent == "demo-profile")
        let folder = profile.appendingPathComponent("NativeMessagingHosts", isDirectory: true)
        let manifest = folder.appendingPathComponent("app.authpass.demo.json")
        let host = try ChromeHost(bundle: bundle)
        let manager = FileManager.default
        let regular = profile.appendingPathComponent("Google/Chrome/NativeMessagingHosts", isDirectory: true)
        try manager.createDirectory(at: regular, withIntermediateDirectories: true)
        let alias = profile.appendingPathComponent("linked/demo-profile", isDirectory: true)
        try manager.createDirectory(at: alias, withIntermediateDirectories: true)
        let link = alias.appendingPathComponent("NativeMessagingHosts", isDirectory: true)
        try manager.createSymbolicLink(at: link, withDestinationURL: regular)
        for wrong in [profile, regular, link] {
            for remove in [false, true] {
                do {
                    try host.register(in: wrong, remove: remove)
                    fatalError("Wrong folder accepted")
                } catch CocoaError.fileWriteNoPermission {}
            }
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        precondition(!manager.fileExists(atPath: manifest.path))
        let foreign = Data("{}".utf8)
        let variant = folder.appendingPathComponent(manifest.lastPathComponent.uppercased())
        for existing in [manifest, variant] {
            try foreign.write(to: existing, options: .withoutOverwriting)
            if manager.fileExists(atPath: manifest.path) {
                for remove in [false, true] {
                    do {
                        try host.register(in: folder, remove: remove)
                        fatalError("Unexpected registration accepted")
                    } catch CocoaError.fileWriteFileExists {}
                }
            }
            let preserved = try Data(contentsOf: existing)
            precondition(preserved == foreign)
            try manager.removeItem(at: existing)
        }
        try host.register(in: folder, remove: true)
        try host.register(in: folder, remove: false)
        try host.register(in: folder, remove: true)
        precondition(!manager.fileExists(atPath: manifest.path))
        try host.register(in: folder, remove: false)
        try host.register(in: folder, remove: false)
        print("Verified host installation, removal, repair and folder checks")
    }
}
