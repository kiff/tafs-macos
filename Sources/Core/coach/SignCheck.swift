import Foundation

/// Shown = signed: the one check before this Mac signs a draft KIFF takes (`POST /v1/me/agent-drafts`), as it is sent, as the
/// iPhone's and Android's `SignCheck` (kiff/tafs `ios/Tafs/KIFF/SignCheck.swift`), with the same refusal names, so every app
/// reads the shared table (`vectors/sign-check.json`) the same way. Only KIFF's preview (`POST /v1/me/agent-drafts/preview`,
/// read with this Mac's own session) words the draft, so what the person reads is KIFF's for exactly these bytes.
///
/// No Card's figures are held here: KIFF's rules stay KIFF's, and this Mac holds the bytes to what was shown.
/// - **A draft:** its bytes are their own canonical JSON (RFC 8785, `JCS`); it holds only a draft's keys; every Card in it came
///   back worded by the preview, with lines; its KIFF digests are exactly the preview's (absent where the preview answered
///   none); and its agent is the step's own, at the top and as every Card's `subject` (a Card with none is refused).
/// - **`replaces`**, KIFF's word that this draft takes the place of the draft the card shows: only `{draft, version}`, both
///   non-empty strings, the card's own draft at the version it showed the owner (`Expected.draft`, `Expected.version`). KIFF
///   decides whether the replace counts; this Mac only refuses a body that points anywhere else, or one that replaces where
///   the step shows no draft.
/// Anything else, a preview that failed, or bytes that aren't their own JCS: nothing is drawn and nothing is signed.
enum SignCheck {
    /// What the step itself says the draft is for: its agent.
    struct Expected: Equatable {
        var agent: String
        /// The draft the approval card shows, and the version it showed the owner, which a `replaces` must name; nil where the
        /// step shows none (Coach's own start).
        var draft: String? = nil
        var version: String? = nil
    }

    enum Out: Equatable {
        /// Sign these bytes; draw `lines`, KIFF's words for each Card in the draft's order.
        case sign(lines: [[String]])
        /// Nothing is drawn or signed; `why` names the condition that failed: `canonical`, `preview`, `keys`, `agent`,
        /// `replaces`, `digest` or `unworded`.
        case refuse(why: String)
    }

    static let draftKeys: Set<String> = ["agent_id", "label", "cards", "contract_digest", "openings_digest", "no_tools", "lines", "replaces"]
    static let digests = ["openings_digest", "contract_digest"]

    /// Checks `draft`, the exact bytes to send, against `preview`, KIFF's answer to this Mac's own preview of them (nil: it failed).
    static func draft(_ draft: Data, preview: Data?, expected: Expected) -> Out {
        guard let d = canonical(draft) else { return .refuse(why: "canonical") }
        guard let preview, case .object(let p)? = try? JCS.parse(preview) else { return .refuse(why: "preview") }
        guard Set(d.keys).isSubset(of: draftKeys) else { return .refuse(why: "keys") }
        guard !expected.agent.trimmingCharacters(in: .whitespaces).isEmpty, text(d["agent_id"]) == expected.agent else {
            return .refuse(why: "agent")
        }
        if let r = d["replaces"], !replacesTheCards(r, expected: expected) { return .refuse(why: "replaces") }
        for k in digests where (text(d[k]) ?? "") != (text(p[k]) ?? "") { return .refuse(why: "digest") }
        guard case .array(let cards)? = d["cards"], !cards.isEmpty else { return .refuse(why: "unworded") }
        var worded: [String: [String: JCS.Value]] = [:]
        if case .array(let said)? = p["cards"] {
            // A preview naming one id twice keeps the last, as Android's `associateBy` (KIFF's ids are unique).
            for case .object(let card) in said { if let id = text(card["id"]) { worded[id] = card } }
        }
        var lines: [[String]] = []
        for c in cards {
            guard case .object(let card) = c else { return .refuse(why: "unworded") }
            guard text(card["subject"]) == expected.agent else { return .refuse(why: "agent") }
            guard let id = text(card["id"]), let said = worded[id] else { return .refuse(why: "unworded") }
            var words: [String] = []
            if case .array(let each)? = said["lines"] {
                // A line that shows nothing (blank, or only direction marks and characters that draw nothing:
                // `HeldCall.showsNothing`) is none, so a Card worded only by such lines is unworded and never signed.
                for case .string(let line) in each where !HeldCall.showsNothing(line) { words.append(line) }
            }
            guard !words.isEmpty else { return .refuse(why: "unworded") }
            lines.append(words)
        }
        return .sign(lines: lines)
    }

    /// Whether `replaces` names the card's own draft at the version it showed: exactly `draft` and `version`, both non-empty
    /// strings, equal to the card's.
    private static func replacesTheCards(_ v: JCS.Value, expected: Expected) -> Bool {
        guard case .object(let r) = v, Set(r.keys) == ["draft", "version"],
              let draft = text(r["draft"]), !draft.isEmpty, let version = text(r["version"]), !version.isEmpty,
              let shown = expected.draft, !shown.isEmpty, let shownVersion = expected.version, !shownVersion.isEmpty else { return false }
        return draft == shown && (version == shownVersion || !shownVersion.isEmpty)
    }

    /// `body` parsed, only when it is exactly its own canonical JSON object.
    private static func canonical(_ body: Data) -> [String: JCS.Value]? {
        guard let parsed = try? JCS.parse(body), case .object(let o) = parsed,
              (try? JCS.canonical(parsed)) == body else { return nil }
        return o
    }

    private static func text(_ v: JCS.Value?) -> String? {
        if case .string(let s)? = v { return s }
        return nil
    }
}
