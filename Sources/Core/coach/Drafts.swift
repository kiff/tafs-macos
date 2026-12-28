import Foundation

/// KIFF's draft of a taf's Cards, as an approval card in Coach names it (`component.draft`), as the
/// iPad's `KIFFClient.AgentDraft` and `DraftCard` (KIFFClient.swift:1197-1395). Read as the session
/// with `GET /v1/me/agent-drafts/{id}`, the iPad's `draft(id:)`, and only read: confirming a draft
/// issues its Cards, which is signed, on the phone.
extension AccountClient {
    struct Draft: Decodable, Equatable {
        /// One Card of a draft, as far as its lines go.
        struct Card: Decodable, Equatable {
            struct Grant: Decodable, Equatable {
                struct PerAction: Decodable, Equatable {
                    let quantity: String
                    let max: Int64
                    var unit: String?
                    var scale: Int?
                }
                /// The grant's scope: the one parameter it's limited on, and the values allowed.
                struct Resources: Decodable, Equatable { let parameter: String; var values: [String]? }
                let action: String
                var title: String?
                var perActionMax: [PerAction]?
                var resources: Resources?
                var entityStates: [String]?
                var nextSteps: [String]?
                /// The categories the grant opens (`irreversible`, `money`, …), as KIFF keeps them. Only KIFF's lines word
                /// an opening, as every term of a Card (`Draft.wordsMissing`).
                var opens: [Opening]?
                struct Opening: Decodable, Equatable {
                    var `class`: String?
                    var argument: String?
                    var value: String?
                }
                /// A purchase rule on the grant (KIFF's `purchase`: how it buys, how much, how often, where). Only KIFF's lines word
                /// it, as every term of a Card (`Draft.wordsMissing`), whatever its shape.
                var purchase: Present?
                /// A key that's there, whatever it holds: what matters is that this app can't word it.
                struct Present: Decodable, Equatable { init(from decoder: Decoder) throws {} }
                /// The tool's kind as the Card signs it, its class as KIFF's tables say, the lowest kind a Card may give it,
                /// and whether review covers it (`kind`, `tool_class`, `kind_floor`, `kind_known`: kiff/cloud
                /// docs/k4-universal-classes.md), as the iPad's. Each read leniently: one of another shape is none.
                var kindText: Loose?
                var toolClassText: Loose?
                var kindFloorText: Loose?
                var kindKnownFlag: LooseBool?
                /// KIFF's own word that no rule knows this tool (`kind_unknown`, a JSON `true` only): drawn "not known",
                /// on any floor, and counted.
                var kindUnknownFlag: LooseBool?
                var kind: String? { kindText?.value }
                var toolClass: String? { toolClassText?.value }
                var kindFloor: String? { kindFloorText?.value }
                var kindKnown: Bool { kindKnownFlag?.value == true }
                var kindUnknown: Bool { kindUnknownFlag?.value == true }
                /// The kinds KIFF lets the person sign this grant as (`kind_choices`, kiff/cloud `kindChoices`), least strict
                /// first: KIFF's own list, never worked out here. Read leniently: anything but a list of words is none.
                var kindChoicesList: LooseList?
                var kindChoices: [String]? { kindChoicesList?.values }
                /// What KIFF does with the grant's calls on its Card (`gate`), served by KIFF (kiff/cloud handlers/card_gate.go)
                /// and never worked out here, as the iPhone's: with `gate_when` (the values an opening holds for, in KIFF's
                /// words), `gate_why: access` and `gate_else` (what the tool's other calls get), `gate_limit: guard` (the only
                /// count is KIFF's daily safety limit) and `gate_from: person_read` (a read the person said, which KIFF counts).
                var gateText: Loose?
                var gateWhyText: Loose?
                var gateElseText: Loose?
                var gateWhenText: Loose?
                var gateLimitText: Loose?
                var gateFromText: Loose?
                var gate: String? { gateText?.value }
                var gateWhy: String? { gateWhyText?.value }
                var gateElse: String? { gateElseText?.value }
                var gateWhen: String? { gateWhenText?.value }
                var gateLimit: String? { gateLimitText?.value }
                var gateFrom: String? { gateFromText?.value }
                enum CodingKeys: String, CodingKey {
                    case action, title, perActionMax = "per_action_max", resources, entityStates = "entity_states", nextSteps = "next_steps"
                    case opens, purchase
                    case kindText = "kind", toolClassText = "tool_class", kindFloorText = "kind_floor", kindKnownFlag = "kind_known", kindUnknownFlag = "kind_unknown", kindChoicesList = "kind_choices"
                    case gateText = "gate", gateWhyText = "gate_why", gateElseText = "gate_else", gateWhenText = "gate_when"
                    case gateLimitText = "gate_limit", gateFromText = "gate_from"
                }
            }
            struct Aggregate: Decodable, Equatable {
                let quantity: String
                let limit: Int64
                let window: String
                var unit: String?
                var scale: Int?
                /// What a total counts (`attempts`, `effects`); left out, KIFF counts attempts for a count and effects
                /// for a sum.
                var measure: String?
                /// The parameter a total is kept per, if any.
                var per: String?
            }
            /// A Card as it is in force, which a draft's Card revises (the iPad's `DraftCard.Terms`).
            struct Terms: Decodable, Equatable {
                /// The Card in force's own id, when KIFF sends it: "Allow this from now on" then checks it's the Card
                /// the draft says it revises (`HoldAllow.matches`). KIFF sends none today.
                var id: String?
                var grants: [Grant]?
                var aggregates: [Aggregate]?
                var onExceed: String?
                /// KIFF's own lines for the Card in force, when it sends them.
                var kiffLines: [String]?
                var subject: String?
                var subjects: [String]?
                var domain: String?
                var environment: String?
                var location: String?
                var validFrom: String?
                var validUntil: String?
                enum CodingKeys: String, CodingKey {
                    case id, grants, aggregates, onExceed = "on_exceed", kiffLines = "lines", subject, subjects, domain, environment, location
                    case validFrom = "valid_from", validUntil = "valid_until"
                }
            }
            var grants: [Grant]?
            var aggregates: [Aggregate]?
            /// What KIFF does with a call past a limit: `owner` holds it for the owner.
            var onExceed: String?
            /// KIFF's own words for the Card, shown as they come.
            var kiffLines: [String]?
            /// The Card in force this one revises, and that Card as it is: what "Allow this from now on" checks a
            /// change against (`HoldAllow.matches`). A Card KIFF marks `unchanged` must read as in force.
            var revises: String?
            var current: Terms?
            var unchanged: Bool?
            var subject: String?
            var subjects: [String]?
            var domain: String?
            var environment: String?
            var location: String?
            var validFrom: String?
            var validUntil: String?
            var holdExpiry: String?
            var revokedAt: String?
            /// The Card's id in the draft, and, on a preview with the person's picks, the digest of its "You said…" lines
            /// that the confirm is held to (`kinds_said`, kiff/cloud k4 › the setup's one approval).
            var id: String?
            var kindsSaid: String?
            enum CodingKeys: String, CodingKey {
                case grants, aggregates, onExceed = "on_exceed", kiffLines = "lines", revises, current, unchanged
                case subject, subjects, domain, environment, location, validFrom = "valid_from", validUntil = "valid_until"
                case holdExpiry = "hold_expiry", revokedAt = "revoked_at", id, kindsSaid = "kinds_said"
            }

            /// A Card KIFF says doesn't change, with the Card in force to show for it.
            var isUnchanged: Bool { unchanged == true && current != nil }
        }

        let id: String
        let agentID: String
        /// draft, confirming, confirmed, rolling_back, failed, discarding, discarded, claimed.
        let status: String
        let version: String
        var cards: [Card]?
        /// An agent that holds no tools: Setup.
        var noTools: Bool?
        /// The name it was submitted with, such as the taf's ("Refunds assistant").
        var label: String?
        /// Cards in force the draft retires.
        var retires: [Retired]?
        /// The held call it was made from ("Allow this from now on"), as KIFF keeps it.
        var fromHold: String?
        /// What its owner reads, by category (KIFF's `category_lines`, cloud#733): drawn in place of the Cards' lines when it
        /// holds any. Only that key, as tafs-windows#556 and tafs-linux#319: KIFF no longer serves a draft's top-level `lines`.
        var mayDo: MayDoLines?
        /// The connections its one approval also makes (KIFF's `connections`, kiff/cloud#927): each app's request by its planque
        /// grant and the digest it was drafted at. A whole job's one card is asked of the phone on these, never on the card's marks.
        var connections: [Connect]?
        struct Connect: Decodable, Equatable {
            let grant: String
            var digest: String?
        }
        enum CodingKeys: String, CodingKey {
            case id, status, version, cards, label, retires, agentID = "agent_id", noTools = "no_tools", fromHold = "from_hold"
            case mayDo = "category_lines", connections
        }

        /// A Card the version doesn't have: confirming removes it. `current` is what it allows now.
        struct Retired: Decodable, Equatable {
            let id: String
            var current: Card.Terms?
        }

        /// A Card (or the Card in force it revises, or one it retires) with terms, a grant or a total, that KIFF sent no
        /// lines for. Only KIFF words a Card, so drawn without its lines the Card would read as less than it allows, or
        /// as nothing: such a draft is never drawn or signed, on any path, before the key (`approval.card_words_missing`).
        /// A Card with no terms and no lines draws empty. A draft that takes a Card away counts as unworded unless it
        /// carries KIFF's lines by category, all read: what goes away is said in them alone.
        var wordsMissing: Bool {
            // Decided on the lines as drawn: blank or direction-only lines are none.
            func unworded(_ grants: [Card.Grant]?, _ aggregates: [Card.Aggregate]?, _ lines: [String]?) -> Bool {
                (!(grants ?? []).isEmpty || !(aggregates ?? []).isEmpty) && Self.visible(lines).isEmpty
            }
            func inForceUnworded(_ terms: Card.Terms?) -> Bool { terms.map { unworded($0.grants, $0.aggregates, $0.kiffLines) } == true }
            return (cards ?? []).contains { unworded($0.grants, $0.aggregates, $0.kiffLines) || inForceUnworded($0.current) }
                || (retires ?? []).contains { inForceUnworded($0.current) }
                // What a version takes away is said only in KIFF's lines by category (a Card taken away draws no panel of
                // its own): a draft that retires a Card with none this app reads would show nothing of what goes.
                || !(retires ?? []).isEmpty && (mayDo?.isEmpty ?? true)
        }
        /// Its Cards can be drawn and signed: sent, and every one with terms worded by KIFF.
        var drawable: Bool { cards != nil && !wordsMissing }
        /// A version's sheet would draw nothing at all: none of KIFF's lines by category, and no Card with a line, now or
        /// after. No yes is given over a blank sheet (`installable`), as Android's and Windows' version sheets hold.
        var drawsNothing: Bool {
            (mayDo?.isEmpty ?? true) && lines().isEmpty && !(cards ?? []).contains { $0.current.map { !Self.lines(of: $0).isEmpty } ?? false }
        }
        /// What a version's sheet gives a yes over: drawable, with something drawn.
        var installable: Bool { drawable && !drawsNothing }

        var confirmed: Bool { status == "confirmed" }
        /// KIFF took the owner's signature for it: confirmed, or confirmed and its key claimed since.
        var signed: Bool { status == "confirmed" || status == "claimed" }
        /// An agent that holds tools: Setup's own draft holds none.
        var holdsTools: Bool { noTools != true }

        /// "Refunds assistant's Card": the name it was submitted with, never its agent id, as the
        /// iPad's `cardTitle`.
        func cardTitle(_ words: Words) -> String {
            // Through `visible`, as every other server text here: no direction mark can reorder it.
            let name = CallNames.shownText(label ?? "")
            return name.isEmpty ? words("card.the_tafs_card") : words("coach.card_of", ["owner": name])
        }

        /// Every Card's lines in one list, as the iPad's `lines`: KIFF's own, Card after Card.
        func lines() -> [String] {
            cardLines().flatMap { $0 }
        }

        /// Each Card's lines, as the iPad's `cardLines`: KIFF's own; none for a Card it sends none for.
        func cardLines() -> [[String]] {
            (cards ?? []).map { Self.lines(of: $0) }
        }

        /// The lines of a Card in force (a revised Card's now, a removed Card's), as the iPad's `Terms.lines`: KIFF's
        /// own; none when it sends none.
        static func lines(of terms: Card.Terms) -> [String] {
            visible(terms.kiffLines)
        }

        /// How a draft's Cards show, as the iPad's `DraftCardsView.Shown`: its new Cards as one, "A new Card" (KIFF
        /// drafts one per tool, and five panels read as five Cards to approve); a changed or unchanged Card alone.
        enum Shown: Equatable {
            /// Every new Card's lines, in the draft's order. A Card whose lines are exactly an earlier one's shows
            /// once; a single line is never dropped for being seen before, since a total names no tool and belongs to
            /// the Card it follows (the owner never reads less than they sign).
            case new(lines: [String])
            /// A Card the version revises, with what it allows now (its terms once, when unchanged), and after.
            case one(now: [String], after: [String], unchanged: Bool)
        }

        /// The new Cards go together where the first of them is; the others keep their place, as the iPad's `shown`.
        func shown() -> [Shown] {
            let all = cards ?? []
            let lines = cardLines()
            let fresh = all.indices.filter { all[$0].current == nil }
            return all.indices.compactMap { i -> Shown? in
                if let current = all[i].current {
                    return .one(now: Self.lines(of: current), after: lines[i], unchanged: all[i].isUnchanged)
                }
                guard i == fresh.first else { return nil }
                var seen = Set<[String]>()
                return .new(lines: fresh.filter { seen.insert(lines[$0]).inserted }.flatMap { lines[$0] })
            }
        }

        /// A Card's lines, as the iPad's `DraftCard.lines`: KIFF's own, and none when it sends none. This app never
        /// words a Card itself.
        static func lines(of card: Card) -> [String] {
            visible(card.kiffLines)
        }

        /// KIFF's lines say what an approval grants: through `visible`, so a direction override can't make a cap read
        /// otherwise than it is; a line that shows nothing (only spaces, direction marks or characters that draw nothing:
        /// `HeldCall.showsNothing`) says nothing, so it isn't one, and a Card with terms and only such lines is unworded.
        static func visible(_ own: [String]?) -> [String] {
            (own ?? []).filter { !HeldCall.showsNothing($0) }.map(CallNames.visible)
        }
    }

    /// A draft as it is now, as the iPad's `KIFFClient.draft(id:)` (KIFFClient.swift:1410): a read
    /// with the session, never signed.
    func draft(id: String) async throws -> Draft {
        try read(try await send("GET", "/v1/me/agent-drafts/\(CloudClient.escaped(id))"))
    }

    /// The draft as KIFF shows it with the person's picks written into its Cards (`?kind=<action>:<kind>`, once each, in
    /// order), as the iPhone's `KIFFClient.draft(id:kinds:)`: its "You said…" lines and each Card's `kinds_said`.
    func draft(id: String, kinds: [String: String]) async throws -> Draft {
        let query = kinds.keys.sorted().map { "kind=" + KindPicks.escapedQuery("\($0):\(kinds[$0] ?? "")") }.joined(separator: "&")
        return try read(try await send("GET", "/v1/me/agent-drafts/\(CloudClient.escaped(id))" + (query.isEmpty ? "" : "?" + query)))
    }

    /// The key a re-ask's Setup read Card is kept under, read as a draft, as the iPhone's: `reask:<grant>`.
    static let reaskPrefix = "reask:"

    /// The path of KIFF's preview of Setup's read Card for planque's re-ask of `grant`, as the iPhone's
    /// `setupReadsPreviewPath` with no picks: the grant and every tool asked, sorted. Picks are made where it's approved,
    /// on the phone or the iPad.
    static func setupReadsPreviewPath(grant: String, tools: [String]) -> String {
        let query = ["grant=" + KindPicks.escapedQuery(grant)] + tools.sorted().map { "tool=" + KindPicks.escapedQuery($0) }
        return "/v1/me/setup-reads/preview?" + query.joined(separator: "&")
    }

    /// Setup's read Card for planque's re-ask, as KIFF would issue it on the approve, as the iPhone's `setupReadsPreview`:
    /// a read with the session, never signed, read as a one-Card draft keyed `reask:<grant>` at the re-ask's digest. This
    /// Mac only draws it.
    func setupReadsPreview(grant: String, ask: AppConnections.Grant.SetupReadsAsk) async throws -> Draft {
        let raw = try await send("GET", Self.setupReadsPreviewPath(grant: grant, tools: ask.tools))
        return try Self.reaskDraft(grant: grant, digest: ask.digest, card: raw)
    }

    /// KIFF's preview answer (one Card) as the draft the card draws, as the iPhone's `reaskDraft`.
    static func reaskDraft(grant: String, digest: String, card: Data) throws -> Draft {
        let object = (try? JSONSerialization.jsonObject(with: card)) as? [String: Any] ?? [:]
        let wrapped: [String: Any] = ["id": reaskPrefix + grant, "agent_id": "", "status": "draft", "version": digest, "cards": [object]]
        guard let draft = try? decoder.decode(Draft.self, from: JSONSerialization.data(withJSONObject: wrapped)) else { throw KIFFError.unreadable }
        return draft
    }

    /// A draft and its bytes as KIFF sent them, for the check that reads every key of its Cards before the security key
    /// signs it (`HoldAllow.keysKnown`), as the iPad's `draftRaw(id:)`.
    func draftRaw(id: String) async throws -> (draft: Draft, raw: Data) {
        let raw = try await send("GET", "/v1/me/agent-drafts/\(CloudClient.escaped(id))")
        return (try read(raw), raw)
    }
}
