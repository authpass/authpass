// Read-only preflight for an installed Mac build. The live handshake also
// checks the peer's audit token, its location and the Chrome parent.
import Foundation
import LightweightCodeRequirements
import Security

@main
struct CheckInstalled {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            print("Usage: check-installed <path to installed AuthPass.app>")
            exit(64)
        }
        let app = URL(fileURLWithPath: CommandLine.arguments[1])
        let host = app.appendingPathComponent("Contents/Helpers/S1Bridge.app")
        let runtime = host.appendingPathComponent("Contents/MacOS/dartaotruntime")
        let bundle = "design.codeux.authpass"
        for (url, identifier) in [(app, bundle), (host, bundle + ".bridge"), (runtime, bundle + ".runtime")] {
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
                print("Missing signed component: \(identifier)")
                exit(1)
            }
            let rule = try OnDiskCodeRequirement(peerRequirement(identifier))
            let result = SecStaticCodeCheckValidityWithOnDiskRequirement(
                code: code, flags: [], requirement: rule)
            guard result.signatureIsValid && result.requirementMatched else {
                print("Rejected \(identifier) (\(result.failureReason))")
                exit(1)
            }
            print("Verified \(identifier)")
        }
    }
}
