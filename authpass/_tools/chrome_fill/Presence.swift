import Foundation
import LocalAuthentication

#if P24_SMOKE
// Only the separate .chooser.smoke bundle and App Group get this driver.
final class Presence {
    let configured = true
    var elapsed: Int64 = 0
    var next = "allow"
    private var pending: ((Bool) -> Void)?

    func check(reason: String, reply: @escaping (Bool) -> Void) {
        let action = next
        next = "allow"
        print("presence")
        fflush(stdout)
        if action == "hold" {
            pending = reply
        } else {
            reply(action == "allow")
        }
    }

    func cancel() {
        pending?(false)
        pending = nil
    }
}
#else
// Inspect enrollment separately from current availability. A lockout or
// temporarily unreachable Watch must never turn a failed prompt into consent.
@available(macOS 15.0, *)
final class Presence {
    private var active: LAContext?
    private let start = ContinuousClock.now

    var elapsed: Int64 {
        let duration = start.duration(to: .now).components
        return duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000
    }

    var configured: Bool {
        let state = LAEnvironment.currentUser.state
        return state.biometry?.isEnrolled == true || !state.companions.isEmpty ||
            LAContext().canEvaluatePolicy(policy, error: nil)
    }

    // Biometrics or a paired Watch stay required where they are set up.
    // Only a Mac with neither falls back to the login password, so the
    // feature also works with password-entry databases on such machines.
    private var biometricsAvailable: Bool {
        let state = LAEnvironment.currentUser.state
        return state.biometry?.isEnrolled == true || !state.companions.isEmpty
    }

    private var policy: LAPolicy {
        guard biometricsAvailable else {
            return .deviceOwnerAuthentication
        }
        let companions = LAEnvironment.currentUser.state.companions
        if !companions.isEmpty && companions.allSatisfy({ $0.type == .watch }) {
            return .deviceOwnerAuthenticationWithBiometricsOrCompanion
        }
        return .deviceOwnerAuthenticationWithBiometrics
    }

    func check(reason: String, reply: @escaping (Bool) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        let method = policy
        guard active == nil, context.canEvaluatePolicy(method, error: nil) else {
            reply(false)
            return
        }
        active = context
        // The system ends its sentence with a period of its own.
        let sentence = reason.hasSuffix(".") ? String(reason.dropLast()) : reason
        context.evaluatePolicy(method, localizedReason: sentence) { success, _ in
            DispatchQueue.main.async {
                guard self.active === context else {
                    reply(false)
                    return
                }
                self.active = nil
                reply(success && self.policy == method)
            }
        }
    }

    func cancel() {
        active?.invalidate()
        active = nil
    }
}
#endif
