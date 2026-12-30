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
        let host = try ChromeHost(bundle: bundle)
        let manager = FileManager.default
        let demo = ChromeHost.Destination.demo(beside: profile.deletingLastPathComponent())
        let regular = ChromeHost.Destination.chrome(home: profile)
        precondition(regular.folder.path == profile.path + "/Library/Application Support/Google/Chrome/NativeMessagingHosts")
        let edge = ChromeHost.Browser.edge.destination(home: profile)
        let brave = ChromeHost.Browser.brave.destination(home: profile)
        let firefox = ChromeHost.Browser.firefox.destination(home: profile)
        precondition(firefox.folder.path == profile.path + "/Library/Application Support/Mozilla/NativeMessagingHosts")
        for browser in [ChromeHost.Browser.chrome, .edge, .brave] {
            precondition(browser.bookmarkKey != ChromeHost.Browser.firefox.bookmarkKey)
        }
        try manager.createDirectory(at: firefox.folder, withIntermediateDirectories: true)
        precondition(edge.folder.path == profile.path + "/Library/Application Support/Microsoft Edge/NativeMessagingHosts")
        precondition(brave.folder == regular.folder)
        precondition(ChromeHost.Browser.chrome.bookmarkKey == ChromeHost.Browser.brave.bookmarkKey)
        precondition(ChromeHost.Browser.chrome.bookmarkKey != ChromeHost.Browser.edge.bookmarkKey)
        try manager.createDirectory(at: edge.folder, withIntermediateDirectories: true)
        let other = ChromeHost.Destination.chrome(home: profile.appendingPathComponent("other"))
        try manager.createDirectory(at: other.folder, withIntermediateDirectories: true)
        try manager.createDirectory(at: regular.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: regular.folder, withDestinationURL: other.folder)
        try reject(host, regular, regular.folder)
        try manager.removeItem(at: regular.folder)
        try manager.createDirectory(at: regular.folder, withIntermediateDirectories: true)
        try manager.createDirectory(at: demo.folder, withIntermediateDirectories: true)
        try reject(host, demo, regular.folder)
        try reject(host, regular, demo.folder)
        try reject(host, regular, other.folder)
        try reject(host, regular, profile)
        try reject(host, edge, regular.folder)
        try reject(host, regular, edge.folder)
        try reject(host, firefox, regular.folder)
        try reject(host, regular, firefox.folder)
        try check(host, firefox)
        try check(host, edge)
        try check(host, regular)
        try check(host, demo)
        print("Verified Chrome, Edge, Brave and Firefox host locations, removal, repair and folder checks")
    }

    static func reject(_ host: ChromeHost, _ destination: ChromeHost.Destination, _ wrong: URL) throws {
        for remove in [false, true] {
            do {
                try host.register(in: wrong, destination: destination, remove: remove)
                fatalError("Wrong folder accepted")
            } catch CocoaError.fileWriteNoPermission {}
        }
    }

    static func check(_ host: ChromeHost, _ destination: ChromeHost.Destination) throws {
        let manager = FileManager.default
        let folder = destination.folder
        let manifest = folder.appendingPathComponent("app.authpass.demo.json")
        func register(remove: Bool) throws {
            try host.register(in: folder, destination: destination, remove: remove)
        }
        func rejectExisting() throws {
            for remove in [false, true] {
                do {
                    try register(remove: remove)
                    fatalError("Unexpected registration accepted")
                } catch CocoaError.fileWriteFileExists {}
            }
        }
        precondition(!manager.fileExists(atPath: manifest.path))
        precondition(host.status(in: destination) == .missing)
        try manager.createSymbolicLink(at: manifest, withDestinationURL: folder.appendingPathComponent("absent"))
        precondition(host.status(in: destination) == .blocked)
        try rejectExisting()
        try manager.removeItem(at: manifest)
        let foreign = Data("{}".utf8)
        let variant = folder.appendingPathComponent(manifest.lastPathComponent.uppercased())
        for existing in [manifest, variant] {
            try foreign.write(to: existing, options: .withoutOverwriting)
            if manager.fileExists(atPath: manifest.path) {
                precondition(host.status(in: destination) == .blocked)
                try rejectExisting()
            }
            let preserved = try Data(contentsOf: existing)
            precondition(preserved == foreign)
            try manager.removeItem(at: existing)
        }
        try register(remove: true)
        try register(remove: false)
        try register(remove: false)
        precondition(host.status(in: destination) == .installed)
        let installed = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any]
        precondition(installed?["path"] as? String == host.helper.path)
        if destination.firefox {
            precondition(installed?["allowed_extensions"] as? [String] == ["autofill@authpass.app"])
            precondition(installed?["allowed_origins"] == nil)
            for key in ["description", "unexpected"] {
                var invalid = installed!
                invalid[key] = false
                try JSONSerialization.data(withJSONObject: invalid).write(to: manifest)
                try rejectExisting()
            }
            for ids in [["other@example.com"], [ChromeHost.firefoxID, "other@example.com"]] {
                var foreign = installed!
                foreign["allowed_extensions"] = ids
                try JSONSerialization.data(withJSONObject: foreign).write(to: manifest)
                try rejectExisting()
            }
        } else {
            precondition(installed?["allowed_origins"] as? [String] == [host.origin])
            precondition(installed?["allowed_extensions"] == nil)
        }
        var moved = installed!
        moved["path"] = folder.appendingPathComponent("another-copy").path
        let previous = try JSONSerialization.data(withJSONObject: moved)
        try previous.write(to: manifest)
        // Another copy's file is reported, never replaced by looking at it.
        precondition(host.status(in: destination) == .stale)
        do {
            try register(remove: true)
            fatalError("Removed another installation")
        } catch CocoaError.fileWriteFileExists {}
        let unchanged = try Data(contentsOf: manifest)
        precondition(unchanged == previous)
        try register(remove: false)
        precondition(host.status(in: destination) == .installed)
        try register(remove: true)
        precondition(!manager.fileExists(atPath: manifest.path))
        if case .demo = destination {
            try register(remove: false)
        }
    }
}
