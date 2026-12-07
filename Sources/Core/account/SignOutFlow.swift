import Foundation

/// Sign out, as every app does it (kiff/tafs contracts/flows/sign-out.json): this Mac's alerts are taken back from tafs
/// cloud first, while the session still holds; then KIFF ends the session. Alerts that can't be taken back stop it before
/// KIFF is asked, and the person chooses Try again or Sign out anyway. KIFF answering 2xx, or 401 (it had ended the session
/// already), signs this Mac out. Any other answer, or none, leaves it signed in, says why, and registers its alerts again.
enum SignOutFlow {
    enum Outcome: Equatable {
        /// KIFF ended the session: this Mac forgets it.
        case signedOut
        /// The alerts couldn't be taken back: KIFF wasn't asked. Try again, or Sign out anyway.
        case asks(why: String)
        /// KIFF didn't end the session: still signed in, with why, and the alerts registered again.
        case stays(why: String)
    }

    /// Whether KIFF's answer ends the session: none thrown (2xx), or a 401.
    static func ends(_ error: Error?) -> Bool {
        guard let error else { return true }
        return (error as? KIFFError)?.endsSession == true
    }

    /// - `inSample`: the sample is left at once, asking no one: it holds nothing of anyone's, has no session at KIFF, and
    ///   its own answers refuse every write (`Sample.answer`), so asking would keep the person in it.
    /// - `takeBack`: takes this Mac's alerts back; nil when taken back (or none to take), else why not.
    /// - `endAtKIFF`: KIFF's sign-out (`POST /v1/auth/device/logout`).
    /// - `registerAgain`: registers this Mac's alerts again, after KIFF didn't end the session.
    @MainActor
    static func run(anyway: Bool, inSample: Bool = false, takeBack: () async -> String?, endAtKIFF: () async throws -> Void,
                    registerAgain: () async -> Void, why: (Error) -> String) async -> Outcome {
        if inSample { return .signedOut }
        if !anyway, let left = await takeBack() { return .asks(why: left) }
        do {
            try await endAtKIFF()
        } catch {
            guard ends(error) else {
                await registerAgain()
                return .stays(why: why(error))
            }
        }
        return .signedOut
    }
}
