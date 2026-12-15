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
        var id: String { item }
    }

    let rows: [Row]
    /// How many more items the list holds past the served ones.
    let more: Int

    var isEmpty: Bool { rows.isEmpty && more == 0 }

    /// One served row, read leniently: a row without an id, a known kind or its line is left out, and the rest still draw.
    struct Served: Decodable {
        let row: Row?
        enum Keys: String, CodingKey { case item, kind, state, line, since, door }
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
                      door: kind == .caseItem ? text(.door) : nil)
        }
    }
}
