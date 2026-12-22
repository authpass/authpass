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
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        precondition(!manager.fileExists(atPath: manifest.path))
        do {
            try host.register(in: profile, remove: false)
            fatalError("Wrong folder accepted")
        } catch CocoaError.fileWriteNoPermission {}
        let foreign = Data("{}".utf8)
        try foreign.write(to: manifest, options: .withoutOverwriting)
        for remove in [false, true] {
            do {
                try host.register(in: folder, remove: remove)
                fatalError("Unexpected registration accepted")
            } catch CocoaError.fileWriteFileExists {}
        }
        let preserved = try Data(contentsOf: manifest)
        precondition(preserved == foreign)
        try manager.removeItem(at: manifest)
        try host.register(in: folder, remove: false)
        try host.register(in: folder, remove: true)
        precondition(!manager.fileExists(atPath: manifest.path))
        try host.register(in: folder, remove: false)
        try host.register(in: folder, remove: false)
        print("Verified host installation, removal, repair and folder checks")
    }
}
