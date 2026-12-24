import Foundation

/// A string, or nothing when it's of another shape or empty.
struct Loose: Decodable, Equatable {
    let value: String?
    init(_ value: String?) { self.value = value }
    init(from decoder: Decoder) throws {
        let text = (try? decoder.singleValueContainer().decode(String.self))?.trimmingCharacters(in: .whitespacesAndNewlines)
        value = (text?.isEmpty ?? true) ? nil : text
    }
}

/// A boolean, or nothing when it's of another shape.
struct LooseBool: Decodable, Equatable {
    let value: Bool?
    init(_ value: Bool?) { self.value = value }
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Bool.self) }
}

/// A list of words, or nothing when it's of another shape: never fails what holds it.
struct LooseList: Decodable, Equatable {
    let values: [String]?
    init(_ values: [String]?) { self.values = values }
    init(from decoder: Decoder) throws { values = try? decoder.singleValueContainer().decode([String].self) }
}

/// What a taf may do, by kind (design/coach-tool-kinds.md §2, §3), as the iPad's `ToolKinds`: each tool of a drafted Card,
/// grouped by the kind it signs, ? guessed where KIFF's floor is below its class, ✓ known only where KIFF says review covers
/// it (`kind_known`), unmarked otherwise; with the kinds the person may pick: KIFF's own `kind_choices`, as served.
enum ToolKind: String, CaseIterable, Comparable {
    case read, write, irreversible, delete, money
    var rank: Int { ToolKind.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: ToolKind, b: ToolKind) -> Bool { a.rank < b.rank }

    /// The group's name and how it runs, as word keys.
    var nameKey: String {
        switch self {
        case .read: return "may_do.kind.read"
        case .write: return "may_do.kind.change"
        case .irreversible: return "may_do.kind.irreversible"
        case .delete: return "may_do.kind.delete"
        case .money: return "may_do.category.money"
        }
    }
}

struct ToolKindRow: Equatable {
    /// `unknown`: a tool KIFF doesn't know, held at its class because unknown is closed, whose app marks it read-only, so
    /// KIFF serves a `read` floor and the person may say it only reads (`may_do.kind.unknown`), as the iPhone's.
    enum Sureness: Equatable { case known, guessed, unmarked, unknown }
    let action: String
    let title: String
    let kind: ToolKind
    let toolClass: ToolKind
    let sureness: Sureness
    let choices: [ToolKind]
    /// Whether `kind` is the person's pick on this approval, not the Card's own.
    var picked: Bool = false
    /// What KIFF does with the grant's calls on its Card, as KIFF serves it (`gate`); `.missing` when it serves none.
    var gate: Gate = .missing
    /// KIFF's own words for the values an opening holds for (`gate_when`), drawn as served; nil when it holds for every call.
    var gateWhen: String? = nil
    /// Only the calls that may hand out access get `gate` (`gate_why: access`); the tool's other calls get `gateElse`.
    var access = false
    /// What the tool's other calls get when `access` (`gate_else`); nil otherwise, or when every call can hand out access.
    var gateElse: Gate? = nil
    /// Whether the row is headed by the tool's ordinary calls: an access gate KIFF says asks or is closed, with what the other
    /// calls get (`gate_else`). An access gate KIFF can't say yet heads the row itself, "not known", as the shared table has it.
    var headedByOthers: Bool { access && gateElse != nil && (gate == .asks || gate == .closed) }
    /// The gate the row is headed by: the ordinary calls' where `headedByOthers`, the access ask or refusal being the one line
    /// under it (`ToolKinds.accessLines`); else its own.
    var headGate: Gate { headedByOthers ? gateElse ?? gate : gate }
    /// The kind a rule of `headGate` is said for: a tool's other calls that KIFF lets through as they come (`gate_else: none`)
    /// are only ever a read or a plain change, whatever the tool's class, so they read as one.
    func headKind(_ base: ToolKind) -> ToolKind {
        headedByOthers && gateElse == ToolKindRow.Gate.none && base > .write ? .write : base
    }
    /// The only count `.limits` rests on is KIFF's daily safety limit (`gate_limit: guard`), not the owner's.
    var guardLimit = false
    /// KIFF's mark that the Card signs this tool a read the person said and counts it (`gate_from: person_read` beside a
    /// `limits` gate for every call): "you said it only reads", with no why and nothing to pick.
    var markedRead = false
    /// The kind KIFF drafted (never the person's pick): KIFF's served gate describes this one. Nil reads `kind`.
    var drafted: ToolKind? = nil
    /// The gate as the draft served it, before any pick's preview: a row the person said only reads keeps its why from it,
    /// so the why, and the pick's Cancel under it, stay. Nil reads `gate`.
    var draftGate: Gate? = nil

    /// What KIFF does with the grant's calls, served by KIFF and never worked out here, as the iPhone's and Android's.
    /// `.missing`: KIFF served no gate, or one of a value this app doesn't know, drawn as not known, never a softer line.
    enum Gate: String, CaseIterable, Hashable {
        case none, asks, limits, open, closed, unknown, missing
        static func of(_ wire: String?) -> Gate { wire.flatMap { $0 == "missing" ? nil : Gate(rawValue: $0) } ?? .missing }
    }

    /// The person said it only reads: signed with the Card's confirm, with KIFF's preview of it.
    var saidReads: Bool { picked && kind == .read }
    /// A `read` floor above its class.
    var readFloor: Bool { choices.first == .read && toolClass > .read }
    /// "It only reads" may be said: on a `read` floor, only where the kind on offer is above a read.
    var mayBeSaidToRead: Bool { readFloor && (picked ? toolClass : kind) > .read }
    /// KIFF served no gate, can't say yet whether a call hands out access, or served `none` on a kind that isn't a read or a
    /// change: the row reads "not known" and says why.
    var gateNotKnown: Bool {
        let k = drafted ?? kind
        return gate == .unknown || gate == .missing || (gate == .none && k != .read && k != .write)
    }
}

enum ToolKinds {
    /// Every grant KIFF shows a class for, once, in the drafted Cards' order; a grant with none isn't drawn.
    /// `picks`: the kinds the person picked on this approval, by action, each kept only where it's one of the row's choices.
    /// `preview`: KIFF's preview of the draft with those picks, once read. A row's gate (`gate`, `gate_why`, `gate_when`,
    /// `gate_else`, `gate_limit`) is then that preview's grant for the same action, so the sheet draws one read with the
    /// "You said…" lines above it. The kind, the floor, the offer to say it only reads, and KIFF's "you said it only reads"
    /// mark (`gate_from`) stay the draft's: a preview marks a pick `person_read` before anything is signed, and the mark
    /// would hide the row's why and its Cancel, so a pick could no longer be taken back (as Android's `withGatesOf`).
    static func rows(_ cards: [AccountClient.Draft.Card], picks: [String: ToolKind] = [:],
                     preview: [AccountClient.Draft.Card]? = nil) -> [ToolKindRow] {
        var previewed: [String: AccountClient.Draft.Card.Grant] = [:]
        for card in preview ?? [] { for g in card.grants ?? [] where previewed[g.action] == nil { previewed[g.action] = g } }
        var seen = Set<String>()
        var rows: [ToolKindRow] = []
        for card in cards {
            for g in card.grants ?? [] {
                guard let cls = g.toolClass.flatMap(ToolKind.init(rawValue:)), seen.insert(g.action).inserted else { continue }
                let floor = g.kindFloor.flatMap(ToolKind.init(rawValue:)) ?? cls
                // A signed kind below KIFF's floor is one KIFF refuses: drawn at the class instead.
                let signed = g.kind.flatMap(ToolKind.init(rawValue:)).flatMap { $0 >= floor ? $0 : nil } ?? cls
                let title = (g.title?.isEmpty == false ? g.title : nil) ?? g.action
                // "Not known" is KIFF's own word (`kind_unknown`), on any floor: a `read` floor where the app marks it
                // read-only and the Card counts its calls, its class elsewhere. Never inferred from the floor.
                let sureness: ToolKindRow.Sureness = g.kindKnown ? .known
                    : (g.kindUnknown ? .unknown : (floor < cls ? .guessed : .unmarked))
                let these = choices(served: g.kindChoices)
                let pick = picks[g.action].flatMap { these.contains($0) ? $0 : nil }
                // The gate the sheet draws: the picks' preview's, once read, else the draft's.
                let served = previewed[g.action] ?? g
                let access = served.gateWhy == "access"
                // A `gate_why` this app doesn't know (anything but `access`) is no gate it can draw: "not known".
                let gate = served.gateWhy == nil || access ? ToolKindRow.Gate.of(served.gate) : .missing
                rows.append(ToolKindRow(action: g.action, title: title, kind: pick ?? signed, toolClass: cls, sureness: sureness,
                                        choices: these, picked: pick != nil, gate: gate, gateWhen: served.gateWhen, access: access,
                                        // No gate_else with an access gate: every call of the tool can give someone access.
                                        gateElse: access ? served.gateElse.map { ToolKindRow.Gate.of($0) } : nil,
                                        guardLimit: served.gateLimit == "guard",
                                        markedRead: ToolKinds.markedRead(g), drafted: signed, draftGate: ToolKinds.gate(g)))
            }
        }
        return rows
    }

    /// KIFF's "you said it only reads" mark, from the draft as served: `gate_from: person_read` beside a `limits` gate for
    /// every call (no access gate).
    static func markedRead(_ g: AccountClient.Draft.Card.Grant) -> Bool {
        g.gateFrom == "person_read" && gate(g) == .limits && g.gateWhy != "access"
    }

    /// A grant's served gate as drawn: a `gate_why` this app doesn't know (anything but `access`) is "not known".
    static func gate(_ g: AccountClient.Draft.Card.Grant) -> ToolKindRow.Gate {
        g.gateWhy == nil || g.gateWhy == "access" ? ToolKindRow.Gate.of(g.gate) : .missing
    }

    /// What a click on a row's mark says, as the iPad's: why KIFF guessed it, or that KIFF checked it for the app. None for
    /// an unmarked row, nor for a known one whose app isn't read yet: "Checked by KIFF for ." would say nothing.
    /// `onPhone`: the approval is made on the phone or the iPad (a re-ask of Setup's reads, which this Mac doesn't approve).
    /// The line which says "It only reads" can be said there (`may_do.kind.unknown_why_phone`) comes back only once an
    /// Android build and an iPhone/iPad build that approve a re-ask are both in customers' hands, as on Windows and Linux
    /// (`lines_on_phone`): until then it would point to an approval no phone people have can give, so such a row just asks
    /// each time (`may_do.kind.unknown_why_write`). The key stays in the words for that day.
    static func why(_ row: ToolKindRow, app: String, _ words: Words, onPhone: Bool = false) -> String? {
        if row.markedRead { return nil }
        if row.sureness == .unknown || row.gateNotKnown { return unknownWhy(row, app: app, words, onPhone: onPhone) }
        switch row.sureness {
        case .guessed: return words("may_do.kind.guessed_why")
        case .known:
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : words("may_do.kind.known_why", ["app": name])
        case .unmarked, .unknown: return nil
        }
    }

    /// Why a tool runs as its gate says, under a row KIFF doesn't know or whose gate isn't known: asks says it asks each time
    /// (and, where "It only reads" is on offer, that it may be said), closed that KIFF refuses it, unknown that KIFF can't yet
    /// say whether a call hands out access, and no gate served that it isn't known. A Card that counts it needs no why line.
    static func unknownWhy(_ row: ToolKindRow, app: String, _ words: Words, onPhone: Bool = false) -> String? {
        // A row the person said only reads keeps the why of the gate it was drafted with, so its Cancel stays.
        // The gate the row is headed by: for one headed by its ordinary calls, theirs, never the access calls' (`headGate`).
        switch row.saidReads ? row.draftGate ?? row.headGate : row.headGate {
        case .asks:
            guard row.mayBeSaidToRead, !onPhone else { return words("may_do.kind.unknown_why_write") }
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : words("may_do.kind.unknown_why", ["app": name])
        case .closed: return words("may_do.kind.unknown_why_closed_write")
        case .unknown: return words("may_do.kind.unknown_why_hands_out")
        case .missing: return words("may_do.kind.unknown_why_gate_missing")
        case .none: return row.gateNotKnown ? words("may_do.kind.unknown_why_gate_missing") : nil
        case .limits, .open: return nil
        }
    }

    /// One gate's rule, as a word key: for the row's own gate or for what its tool's other calls get.
    static func ruleKey(_ gate: ToolKindRow.Gate, kind: ToolKind, guardLimit: Bool) -> String {
        switch gate {
        case .none:
            switch kind {
            case .read: return "may_do.kind.read_rule"
            case .write: return "may_do.kind.change_rule"
            default: return "may_do.kind.unknown"
            }
        case .closed: return "may_do.kind.closed"
        case .asks: return kind == .money ? "may_do.kind.asks_always" : "may_do.kind.asks_each"
        case .limits: return guardLimit ? "may_do.kind.opened_guard_limit" : "may_do.kind.opened_limits"
        case .open: return "may_do.kind.opened_no_limit"
        case .unknown, .missing: return "may_do.kind.unknown"
        }
    }

    /// How a row's calls run, from the gate KIFF serves for them, never from the kind alone. With `gate_when`, the rule holds
    /// only for the values KIFF names in its own words, and every other call is closed.
    static func rule(_ row: ToolKindRow, _ words: Words) -> String {
        let rule = words(ruleKey(row.headGate, kind: row.headKind(row.drafted ?? row.kind), guardLimit: row.guardLimit))
        return row.gateWhen.map { words("may_do.kind.rule_when", ["rule": rule, "when": $0]) } ?? rule
    }

    /// For an access gate, the lines under the heading: where it's headed by the tool's ordinary calls (`headedByOthers`), the
    /// one line that the calls that can give someone access ask, or are closed; where every call can, that alone; where KIFF
    /// can't say yet what the access calls get, what the other calls get. Empty otherwise.
    static func accessLines(_ row: ToolKindRow, _ words: Words) -> [String] {
        guard row.access else { return [] }
        // Only a gate KIFF says asks or is closed names what the access calls do; one it can't say yet names nothing.
        let first: [String] = row.gate == .asks ? [words("may_do.kind.access_asks")]
            : row.gate == .closed ? [words("may_do.kind.access_closed")] : []
        guard let other = row.gateElse else { return first.isEmpty ? [] : [words("may_do.kind.access_every")] }
        // Headed by the ordinary calls: the access line alone. Not (a gate KIFF can't say yet): what the others get, under it.
        return row.headedByOthers ? first
            : first + [words("may_do.kind.access_else", ["rule": words(ruleKey(other, kind: row.drafted ?? row.kind, guardLimit: row.guardLimit))])]
    }

    /// How many tools here KIFF doesn't know, for the section's count (`may_do.kind.unknown_count`).
    static func unknownCount(_ rows: [ToolKindRow]) -> Int { rows.filter { $0.sureness == .unknown }.count }

    /// The kinds the person may pick: KIFF's own `kind_choices` for the grant, in its order, as the iPhone's and Android's.
    /// Never worked out here (the old ladder offered `write` on a `read` floor, which KIFF won't issue). None served, or a
    /// list with a kind this app doesn't know, is no choice: the row shows its kind, and nothing is offered to change it.
    /// The picks KIFF serves for their grants in `draft` (`kind_choices`, the first grant for each action, as `rows` draws
    /// it); none without the draft. A pick it doesn't serve is never stored, previewed or signed, as the other apps'.
    static func servedPicks(_ picks: [String: ToolKind], in draft: AccountClient.Draft?) -> [String: ToolKind] {
        var served: [String: [ToolKind]] = [:]
        for card in draft?.cards ?? [] {
            for g in card.grants ?? [] where served[g.action] == nil { served[g.action] = choices(served: g.kindChoices) }
        }
        return picks.filter { action, kind in served[action]?.contains(kind) == true }
    }

    static func choices(served: [String]?) -> [ToolKind] {
        let kinds = (served ?? []).compactMap(ToolKind.init(rawValue:))
        return kinds.count == served?.count ? kinds : []
    }

    /// The rows by kind, in the screen's order, and within a kind by what KIFF serves for their calls (its gate, the values
    /// it holds for, and for an access gate what the other calls get), so one heading never holds two rules. A read the person
    /// said, picked here or marked by KIFF, stays under its class, in every app.
    static func groups(_ rows: [ToolKindRow]) -> [(kind: ToolKind, rows: [ToolKindRow])] {
        ToolKind.allCases.flatMap { kind -> [(kind: ToolKind, rows: [ToolKindRow])] in
            ToolKindRow.Gate.allCases.flatMap { gate -> [(kind: ToolKind, rows: [ToolKindRow])] in
                // Headed by what the tool's ordinary calls get, where KIFF says (`headGate`, `headKind`).
                let these = rows.filter { $0.headKind($0.picked || $0.markedRead ? $0.toolClass : $0.kind) == kind && $0.headGate == gate }
                var order: [String] = []
                var byRule: [String: [ToolKindRow]] = [:]
                for row in these {
                    // An access row keeps what its access calls get (`gate`) in the key: two tools headed alike by their ordinary
                    // calls, one whose access calls ask and one whose are refused, are two headings, each with its own line.
                    let key = [row.gateWhen ?? "", row.access ? "access:\(row.gate.rawValue)" : "", row.gateElse?.rawValue ?? "", row.guardLimit ? "guard" : ""]
                        .joined(separator: "\u{1F}")
                    if byRule[key] == nil { order.append(key) }
                    byRule[key, default: []].append(row)
                }
                return order.map { (kind, byRule[$0] ?? []) }
            }
        }
    }
}
