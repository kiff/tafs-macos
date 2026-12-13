import Foundation

/// Voice calls with a taf (kiff/tafs docs/voice.md), as the iPhone's `TafsCloud+Voice`: consent A read in the app's
/// language, given and withdrawn, and a call's start. tafs cloud decides; the Mac draws what it answers.
extension CloudClient {
    /// Whether calls are on, consent A as given, and its words in the app's language (`GET /v1/me/voice`).
    func voiceConsent() async throws -> VoiceConsentRead {
        try await get("/v1/me/voice", saying: true)
    }

    /// The yes to consent A, naming the version and SHA-256 of the words drawn; 409 `consent_changed` when they aren't
    /// the ones in force, so a yes never covers words the person didn't see.
    func giveVoiceConsent(version: String, sha256: String) async throws -> VoiceConsentRead {
        try decoded(try await post("/v1/me/voice/consent", ["version": version, "sha256": sha256]))
    }

    /// Withdraws consent A, which ends an open call at once.
    func withdrawVoiceConsent() async throws -> VoiceConsentRead {
        try decoded(try await delete("/v1/me/voice/consent"))
    }

    /// Starts a call with the taf tafs cloud knows as `cloudID`, in the BCP 47 `lang` the person speaks. The id is tafs
    /// cloud's own, never the KIFF agent the app keys a taf by (`not_your_taf`). tafs cloud checks the switch, consent A,
    /// that the taf is the person's and isn't Coach, and the minutes, then answers the relay's address and the call's
    /// one-time credentials.
    func startVoice(cloudID: String, lang: String) async throws -> VoiceStart {
        try decoded(try await post("/v1/tafs/\(CloudClient.escaped(cloudID))/voice/session", ["lang": lang]))
    }

    /// Ends the call tafs cloud started as `call` (`POST /v1/me/voice/end {call}`, kiff/tafs docs/voice.md › The end), as
    /// the phones' End: the relay's socket may already be gone, so this frees the account's call whatever the relay heard,
    /// and names it, so only that call ends. A refusal changes nothing.
    func endVoice(call: String) async throws {
        _ = try await post("/v1/me/voice/end", ["call": call])
    }
}
