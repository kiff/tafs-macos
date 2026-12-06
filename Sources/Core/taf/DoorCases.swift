import Foundation

/// A door's cases (kiff/tafs `docs/doors.md`, "Cases"), as the iPad's `TafsCloud.DoorCase`: one per mail thread, served the
/// same way to every app. The Mac draws what tafs cloud sends and decides nothing itself: the case's status, its messages,
/// the taf's proposal and its reason, and the only buttons it may draw (`actions`), each in tafs cloud's words. Kept only
/// where tafs cloud keeps cases; elsewhere the list is empty and the held replies and knocks work as before.
struct DoorCase: Decodable, Equatable, Identifiable {
    let id: String
    let door: String
    var app: String? = nil
    var label: String? = nil
    let from: String
    var name: String? = nil
    var subject: String? = nil
    /// `waiting_on_you`, `working`, `handled`, `waiting_on_them` or `closed`: tafs cloud's, never worked out here.
    let status: String
    var proposal: Proposal? = nil
    var closed: String? = nil
    let at: String
    var messages: [Message] = []
    var actions: [Action] = []

    enum CodingKeys: String, CodingKey { case id, door, app, label, from, name, subject, status, proposal, closed, at, messages, actions }

    /// Who wrote, as the screen names them: their name, else how the door has them.
    var who: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? from }

    struct Proposal: Decodable, Equatable {
        /// `draft`, `needs_you` or `archive`.
        let kind: String
        var reason: Reason? = nil
        var draft: Draft? = nil
        var cantDo: Bool? = nil
        enum CodingKeys: String, CodingKey { case kind, reason, draft, cantDo = "cant_do" }
    }

    /// The taf's one line for the owner, labelled as the taf's. It decides nothing, and is drawn as given.
    struct Reason: Decodable, Equatable {
        var by: String? = nil
        let label: String
        let text: String
        enum CodingKeys: String, CodingKey { case by, label, text }
        /// Drawn only as the taf's, with a label and a text that aren't blank, as every app draws it.
        var shown: Bool {
            by == "taf" && !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The taf's held reply: to the thread's sender only, with tafs cloud's hash of its exact text.
    struct Draft: Decodable, Equatable {
        let to: String
        var name: String? = nil
        let subject: String
        let text: String
        let textSHA256: String
        enum CodingKeys: String, CodingKey { case to, name, subject, text, textSHA256 = "text_sha256" }
        /// The text drawn here is the text tafs cloud holds: `hash` of it (this Mac's SHA-256, hex, of its UTF-8) equals
        /// `text_sha256`. Only then is Send of the draft as drawn offered and signed, as the other apps.
        func drawnAsServed(_ hash: (String) -> String) -> Bool { hash(text) == textSHA256 }
    }

    struct Message: Decodable, Equatable, Identifiable {
        let id: String
        /// `in` (the writer's) or `out` (a reply sent).
        let dir: String
        let from: String
        var name: String? = nil
        var to: String? = nil
        var subject: String? = nil
        var text: String? = nil
        var attachments: Int? = nil
        var proof: String? = nil
        let at: String
        var run: String? = nil
        enum CodingKeys: String, CodingKey { case id, dir, from, name, to, subject, text, attachments, proof, at, run }
    }

    /// One button: what's sent, its words, and for the signed ones the words the security key's sheet shows.
    struct Action: Decodable, Equatable, Identifiable {
        let id: String
        let label: String
        var signed: Bool? = nil
        var prompt: String? = nil
        enum CodingKeys: String, CodingKey { case id, label, signed, prompt }
        /// Signed when tafs cloud marks it, and always for Send and Reply myself, so a send never goes unsigned.
        var isSigned: Bool { signed == true || id == "send" || id == "reply_myself" }
    }
}

/// The list, read whole: a case that doesn't read fails the read, so the screen keeps its last list and says it wasn't read,
/// never drops a case waiting on the owner without a sign.
struct DoorCaseList: Decodable, Equatable {
    var cases: [DoorCase] = []
    enum CodingKeys: String, CodingKey { case cases }
}

extension CloudClient {
    func casesPath(_ taf: String) -> String { "/v1/tafs/\(Self.escaped(taf))/cases" }

    /// The taf's cases, waiting on the owner first, as tafs cloud orders them.
    func cases(_ taf: String) async throws -> [DoorCase] {
        let list: DoorCaseList = try await get(casesPath(taf), saying: true)
        return list.cases
    }

    /// One case, served bare, with its messages and the taf's proposal.
    func doorCase(_ taf: String, case id: String) async throws -> DoorCase {
        try await get(casesPath(taf) + "/\(Self.escaped(id))", saying: true)
    }

    /// One of the case's unsigned actions (Close, Archive, Keep, Undo, Pair, Do it with what to do). A signed one goes
    /// through `KeyAct.caseAction` and `signedDoorChange`, never here. An action the case doesn't offer now is 409.
    func caseAction(_ taf: String, case id: String, action: String, say: String? = nil) async throws {
        var body = ["action": action]
        if let say { body["say"] = say }
        _ = try await doorChange("POST", casesPath(taf) + "/\(Self.escaped(id))/actions", body: body)
    }
}
