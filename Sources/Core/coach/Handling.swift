import Foundation

/// The taf's running list, one block of its chat (kiff/tafs docs/chat.md › What I'm handling): its open cases and its
/// scheduled runs paused on the person, as tafs cloud serves them beside the thread. Served only while that block's switch
/// is on, so an absent list draws nothing, and nothing else in the chat reads it.
struct Handling: Equatable {
    enum Kind: Equatable { case caseItem, run }
    enum State: Equatable { case waitingOnYou, working, waitingOnThem, other }

    struct Row: Equatable, Identifiable {
        /// The case's or the run's id, which opens it.
        let item: String
        let kind: Kind
        let state: State
        /// tafs cloud's own words for the state ("Needs you"), drawn as served.
        let line: String
        let since: Date?
        /// A case's door, by its name in the person's language as tafs cloud serves it ("Email"): never a writer's words.
        let door: String?
        /// What a tap opens, as tafs cloud names it (`open`); nil when it names none this app has.
        var open: Open? = nil
        var id: String { item }
    }

    let rows: [Row]
    /// How many more items the list holds past the served ones.
    let more: Int

    var isEmpty: Bool { rows.isEmpty && more == 0 }

    /// One served row, read leniently: a row without an id, a known kind or its line is left out, and the rest still draw.
    struct Served: Decodable {
        let row: Row?
        enum Keys: String, CodingKey { case item, kind, state, line, since, door, open }
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: Keys.self) else { row = nil; return }
            func text(_ key: Keys) -> String? { DoorCase.line((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) }
            guard let item = text(.item), let line = text(.line) else { row = nil; return }
            let kind: Kind
            switch (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil {
            case "case": kind = .caseItem
            case "run": kind = .run
            default: row = nil; return
            }
            let state: State
            switch (try? c.decodeIfPresent(String.self, forKey: .state)) ?? nil {
            case "waiting_on_you": state = .waitingOnYou
            case "working": state = .working
            case "waiting_on_them": state = .waitingOnThem
            default: state = .other
            }
            row = Row(item: item, kind: kind, state: state, line: line, since: text(.since).flatMap(Record.time),
                      door: kind == .caseItem ? text(.door) : nil,
                      open: (try? c.decodeIfPresent(Open.self, forKey: .open)) ?? nil)
        }
    }
}

extension Handling {
    /// What a row opens (tafs cloud's `open`): a case, or a run on the taf's Activity. Any other screen opens nothing.
    enum Open: Equatable, Decodable {
        case caseItem(taf: String, id: String)
        case run(taf: String, id: String)

        enum Keys: String, CodingKey { case screen, taf, `case`, run }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            let taf = try c.decode(String.self, forKey: .taf)
            switch try c.decode(String.self, forKey: .screen) {
            case "case": self = .caseItem(taf: taf, id: try c.decode(String.self, forKey: .case))
            case "activity": self = .run(taf: taf, id: try c.decode(String.self, forKey: .run))
            default: throw DecodingError.dataCorruptedError(forKey: .screen, in: c, debugDescription: "a screen this app doesn't open")
            }
        }

        /// Whether it opens in `taf`, the one whose chat shows the list: never another taf's.
        func opens(in taf: String) -> Bool {
            switch self {
            case .caseItem(let t, _), .run(let t, _): return t == taf
            }
        }
    }
}
