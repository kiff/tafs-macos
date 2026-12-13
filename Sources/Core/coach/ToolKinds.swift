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
    enum Sureness: Equatable { case known, guessed, unmarked }
    let action: String
    let title: String
    let kind: ToolKind
    let toolClass: ToolKind
    let sureness: Sureness
    let choices: [ToolKind]
}

enum ToolKinds {
    /// Every grant KIFF shows a class for, once, in the drafted Cards' order; a grant with none isn't drawn.
    static func rows(_ cards: [AccountClient.Draft.Card]) -> [ToolKindRow] {
        var seen = Set<String>()
        var rows: [ToolKindRow] = []
        for card in cards {
            for g in card.grants ?? [] {
                guard let cls = g.toolClass.flatMap(ToolKind.init(rawValue:)), seen.insert(g.action).inserted else { continue }
                let kind = g.kind.flatMap(ToolKind.init(rawValue:)) ?? cls
                let floor = g.kindFloor.flatMap(ToolKind.init(rawValue:)) ?? cls
                let title = (g.title?.isEmpty == false ? g.title : nil) ?? g.action
                let sureness: ToolKindRow.Sureness = g.kindKnown ? .known : (floor < cls ? .guessed : .unmarked)
                rows.append(ToolKindRow(action: g.action, title: title, kind: kind, toolClass: cls, sureness: sureness,
                                        choices: choices(floor: floor, toolClass: cls)))
            }
        }
        return rows
    }

    /// What a click on a row's mark says, as the iPad's: why KIFF guessed it, or that KIFF checked it for the app. None for
    /// an unmarked row, nor for a known one whose app isn't read yet: "Checked by KIFF for ." would say nothing.
    static func why(_ row: ToolKindRow, app: String, _ words: Words) -> String? {
        switch row.sureness {
        case .guessed: return words("may_do.kind.guessed_why")
        case .known:
            let name = app.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : words("may_do.kind.known_why", ["app": name])
        case .unmarked: return nil
        }
    }

    static func choices(floor: ToolKind, toolClass: ToolKind) -> [ToolKind] {
        if toolClass == .money || floor == .money { return [.money] }
        return ToolKind.allCases.filter { $0 >= floor && $0 <= .delete }
    }

    static func groups(_ rows: [ToolKindRow]) -> [(kind: ToolKind, rows: [ToolKindRow])] {
        ToolKind.allCases.compactMap { kind in
            let these = rows.filter { $0.kind == kind }
            return these.isEmpty ? nil : (kind, these)
        }
    }
}
