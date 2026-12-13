import Foundation

/// The paused run asked to go on once KIFF took the answer to its held call, as the iPad's `continueHeld` (kiff/tafs#206) and
/// Windows' `HeldContinue`: tafs cloud's `POST /v1/tafs/{taf}/holds/{hold}/continue`, as the session, by tafs cloud's taf id and
/// KIFF's hold id. A refusal is never swallowed: a run that had already ended says so in tafs cloud's words (`run_ended`, with
/// `hold_run_ended`'s line in the person's language), and another refusal says what didn't go through and why. A run KIFF's
/// alert continued first answers 409 (`not_paused`): it went on, so nothing is said. KIFF's alert and the hold's expiry still
/// continue a run this misses.
enum HeldContinue {
    /// tafs cloud's continue for the taf's hold.
    static func path(taf: String, hold: String) -> String {
        "/v1/tafs/\(CloudClient.escaped(taf))/holds/\(CloudClient.escaped(hold))/continue"
    }

    /// What Needs you says after it: nothing once tafs cloud took it (`error` nil), or when the run already went on (409);
    /// tafs cloud's own words when it sent some (the run had ended, in the person's language); otherwise
    /// "{summary} didn't go through." with why: tafs cloud's refusal, or, when it wasn't reached, that it wasn't.
    static func said(_ words: Words, summary: String, error: Error?) -> String? {
        guard let error else { return nil }
        if let refusal = error as? CloudRefusal {
            if refusal.status == 409 { return nil }
            if let own = refusal.words?.trimmingCharacters(in: .whitespacesAndNewlines), !own.isEmpty { return own }
            return words("common.didnt_go_through", ["what": summary, "why": refusal.why(words)])
        }
        return words("common.didnt_go_through", ["what": summary, "why": words("error.offline")])
    }

    /// The chat that asked, as tafs cloud's continue answers it (`chat: {taf, session}`, the iPad's `AskingChat`): tafs
    /// cloud's taf id, or Coach's `setup`, and the chat's session.
    struct AskingChat: Equatable {
        let taf: String
        let session: String
    }

    /// The continue answer's chat, read leniently, as the iPad's `HeldContinued`: none when it's missing, empty or of
    /// another shape, so an answer this Mac can't read opens nothing.
    static func askingChat(_ answer: Data) -> AskingChat? {
        guard let o = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any], let chat = o["chat"] as? [String: Any],
              let taf = (chat["taf"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !taf.isEmpty,
              let session = (chat["session"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !session.isEmpty
        else { return nil }
        return AskingChat(taf: taf, session: session)
    }

    /// Back to the chat that asked after an approval on Needs you (design/approve-back-to-chat-mockup), as the iPad's
    /// `backTo`: only the held call's own taf's chat, or Coach's; another taf's chat opens nothing, and Needs you stays.
    static func backTo(_ chat: AskingChat?, heldBy taf: String) -> AskingChat? {
        guard let chat, chat.taf == taf || chat.taf == CoachStart.agentID else { return nil }
        return chat
    }
}

extension CloudClient {
    /// Asks tafs cloud to continue the taf's run that paused on the hold KIFF just took an answer to (`HeldContinue`), and
    /// gives the chat that asked, when tafs cloud names it.
    @discardableResult
    func continueHeld(taf: String, hold: String) async throws -> HeldContinue.AskingChat? {
        HeldContinue.askingChat(try await post(HeldContinue.path(taf: taf, hold: hold), [String: String]()))
    }
}
