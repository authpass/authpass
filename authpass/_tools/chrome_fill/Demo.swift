import Cocoa
import CryptoKit
import FlutterMacOS

// One ephemeral session per demo Runner. Keep the private key material on
// this side of the native messaging bridge, including during pairing.
private struct Session {
    let app: String
    let code: String
    let signer: Curve25519.Signing.PublicKey
    let replies: SymmetricKey

    init?(_ args: [String: String]) throws {
        guard let run = args["run"], let signing = args["signing"], let box = args["box"],
              let signingBytes = Data(base64Encoded: signing), let boxBytes = Data(base64Encoded: box)
        else { return nil }
        signer = try Curve25519.Signing.PublicKey(rawRepresentation: signingBytes)
        let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: boxBytes)
        let key = Curve25519.KeyAgreement.PrivateKey()
        app = key.publicKey.rawRepresentation.base64EncodedString()
        let shared = try key.sharedSecretFromKeyAgreement(with: recipient)
        let transcript = ["AuthPass demo 1", run, app, signing, box].joined(separator: "\n")
        func derive(_ label: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(transcript.utf8),
                                          sharedInfo: Data(label.utf8), outputByteCount: 32)
        }
        replies = derive("replies")
        code = derive("compare").withUnsafeBytes { bytes in
            bytes.prefix(4).map { String(format: "%02X", $0) }.joined()
        }
    }

    func verify(_ args: [String: String]) -> Bool {
        guard args["app"] == app, let body = args["body"], let signature = args["signature"],
              let bytes = Data(base64Encoded: signature) else { return false }
        return signer.isValidSignature(bytes, for: Data(body.utf8))
    }

    func seal(_ args: [String: String]) throws -> String? {
        guard args["app"] == app, let body = args["body"], let reply = args["reply"]
        else { return nil }
        return try AES.GCM.seal(Data(reply.utf8), using: replies, authenticating: Data(body.utf8))
            .combined?.base64EncodedString()
    }
}

// Dedicated demo Runner. No vault, keychain, analytics or cloud plugins.
func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {
    let messenger = registry.registrar(forPlugin: "ChromeDemo").messenger
    let channel = FlutterMethodChannel(name: "authpass/chrome-demo", binaryMessenger: messenger)
    var session: Session?
    let presence = Presence()
    channel.setMethodCallHandler { call, result in
        let args = call.arguments as? [String: String] ?? [:]
        switch call.method {
#if P24_SMOKE
        case "smoke":
            result(true)
            return
        case "simulate":
            if let action = call.arguments as? String {
                if action == "expire" {
                    presence.elapsed += 900_000
                } else {
                    presence.next = action
                }
            }
            result(nil)
            return
#else
        case "smoke":
            result(false)
            return
#endif
        case "configured":
            result(presence.configured)
            return
        case "elapsed":
            result(presence.elapsed)
            return
        case "authenticate":
            guard let reason = call.arguments as? String, !reason.isEmpty else {
                result(false)
                return
            }
            presence.check(reason: reason) { result($0) }
            return
        case "cancelAuthentication":
            presence.cancel()
            result(nil)
            return
        case "offer":
            session = try? Session(args)
            result(session.map { ["app": $0.app, "code": $0.code] })
            return
        case "verify":
            result(session?.verify(args) ?? false)
            return
        case "seal":
            result(try? session?.seal(args))
            return
        case "forget":
            session = nil
        default:
            break
        }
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
