import LightweightCodeRequirements
import Security

// Apple re-signs both TestFlight and Store downloads. Ask the OS for
// the running process's validated team and distribution channel instead
// of assuming the leaf certificate belongs to the submitting developer.
func peerRequirement(_ identifier: String) throws -> ProcessCodeRequirement {
    try ProcessCodeRequirement.allOf {
        TeamIdentifier("64ZPC769JY")
        SigningIdentifier(identifier)
        ValidationCategory.in(.developerID, .testflight, .appStore)
    }
}

@_cdecl("s1CheckIdentity")
func checkIdentity(_ guest: SecCode, _ identifier: UnsafePointer<CChar>) -> Bool {
    do {
        let requirement = try peerRequirement(String(cString: identifier))
        let result = SecCodeCheckValidityWithProcessRequirement(
            code: guest, flags: [], requirement: requirement)
        return result.signatureIsValid && result.requirementMatched
    } catch {
        return false
    }
}
