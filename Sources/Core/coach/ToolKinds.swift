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

/// What a taf may do, by kind (design/coach-tool-kinds.md §2, §3), as the iPad's `ToolKinds`: each tool of a drafted Card,
/// grouped by the kind it signs, ? guessed where KIFF's floor is below its class, ✓ known only where KIFF says review covers
/// it (`kind_known`), unmarked otherwise; with the kinds the person may pick, from KIFF's `kind_floor` up, never into money.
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
    var ruleKey: String {
        switch self {
        case .read: return "may_do.kind.read_rule"
        case .write: return "may_do.kind.change_rule"
        case .irreversible: return "may_do.kind.asks_each"
        case .delete: return "may_do.kind.closed"
        case .money: return "may_do.kind.asks_always"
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
    /// The person said it only reads: signed with the Card's confirm, with KIFF's preview of it.
    /// The tool is said to only read: picked on this approval, or a read the Card already signs for a tool KIFF doesn't know
    /// (KIFF then runs it as a read within the Card's limits), so it's never offered again, and never "asks you each time".
    var saidReads: Bool { kind == .read && toolClass > .read && (picked || sureness == .unknown) }
    /// A `read` floor above its class: "It only reads" may be said. Off it, or on a read class, KIFF only asks each time.
    var mayBeSaidToRead: Bool { choices.contains(.read) && toolClass > .read }
}

enum ToolKinds {
    /// Every grant KIFF shows a class for, once, in the drafted Cards' order; a grant with none isn't drawn.
    /// `picks`: the kinds the person picked on this approval, by action, each kept only where it's one of the row's choices.
    static func rows(_ cards: [AccountClient.Draft.Card], picks: [String: ToolKind] = [:]) -> [ToolKindRow] {
        var seen = Set<String>()
        var rows: [ToolKindRow] = []
        for card in cards {
            for g in card.grants ?? [] {
                guard let cls = g.toolClass.flatMap(ToolKind.init(rawValue:)), seen.insert(g.action).inserted else { continue }
                let signed = g.kind.flatMap(ToolKind.init(rawValue:)) ?? cls
                let floor = g.kindFloor.flatMap(ToolKind.init(rawValue:)) ?? cls
                let title = (g.title?.isEmpty == false ? g.title : nil) ?? g.action
                // "Not known" is KIFF's own word (`kind_unknown`), on any floor: a `read` floor where the app marks it
                // read-only and the Card counts its calls, its class elsewhere. Never inferred from the floor.
                let sureness: ToolKindRow.Sureness = g.kindKnown ? .known
                    : (g.kindUnknown ? .unknown : (floor < cls ? .guessed : .unmarked))
                let these = choices(floor: floor, toolClass: cls)
                let pick = picks[g.action].flatMap { these.contains($0) ? $0 : nil }
                rows.append(ToolKindRow(action: g.action, title: title, kind: pick ?? signed, toolClass: cls, sureness: sureness,
                                        choices: these, picked: pick != nil))
            }
        }
        return rows
    }

    /// What a click on a row's mark says, as the iPad's: why KIFF guessed it, or that KIFF checked it for the app. None for
    /// an unmarked row, nor for a known one whose app isn't read yet: "Checked by KIFF for ." would say nothing.
    /// `onPhone`: the approval is made on the phone or the iPad (a re-ask of Setup's reads, which this Mac doesn't approve),
    /// so "It only reads" is said there, and the line says so (`may_do.kind.unknown_why_phone`).
    static func why(_ row: ToolKindRow, app: String, _ words: Words, onPhone: Bool = false) -> String? {
        switch row.sureness {
        case .guessed: return words("may_do.kind.guessed_why")
        case .known:
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : words("may_do.kind.known_why", ["app": name])
        case .unmarked: return nil
        case .unknown where row.saidReads && !row.picked:
            // The Card already signs it as a read: the mark says so, and there's nothing more to say or ask.
            return nil
        case .unknown:
            // "It only reads" is offered only on a `read` floor; on any other, only that KIFF asks each time.
            guard row.mayBeSaidToRead else { return words("may_do.kind.unknown_why_write") }
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : words(onPhone ? "may_do.kind.unknown_why_phone" : "may_do.kind.unknown_why", ["app": name])
        }
    }

    /// How many tools here KIFF doesn't know, for the section's count (`may_do.kind.unknown_count`).
    static func unknownCount(_ rows: [ToolKindRow]) -> Int { rows.filter { $0.sureness == .unknown }.count }

    /// From the floor up to delete; money stays money. On a `read` floor above a read class: `read`, or the class and
    /// stricter, never `write` (KIFF's `kindBelowFloor`).
    static func choices(floor: ToolKind, toolClass: ToolKind) -> [ToolKind] {
        if toolClass == .money || floor == .money { return [.money] }
        if floor == .read, toolClass > .read { return [.read] + ToolKind.allCases.filter { $0 >= toolClass && $0 <= .delete } }
        return ToolKind.allCases.filter { $0 >= floor && $0 <= .delete }
    }

    /// The rows by kind, in the screen's order. A row the person said only reads stays under its class, marked so: their
    /// read isn't "always allowed" (it runs on its own only within the Card's count, and an amount still asks).
    static func groups(_ rows: [ToolKindRow]) -> [(kind: ToolKind, rows: [ToolKindRow])] {
        ToolKind.allCases.compactMap { kind in
            let these = rows.filter { ($0.picked ? $0.toolClass : $0.kind) == kind }
            return these.isEmpty ? nil : (kind, these)
        }
    }
}
