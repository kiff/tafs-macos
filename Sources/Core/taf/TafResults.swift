import Foundation

/// A run's result in the taf's chat (kiff/tafs docs/api.md, "A run's result"): what a
/// run no person's chat, agent or door started (an app's event, its timetable, Run now) found, as a card in the taf's chat.
/// tafs cloud serves it in `GET /v1/tafs/{id}/conversation`'s `results[]`, one per run, replaced in place by its `id`.
///
/// Every word may be a stranger's (an email's sender): it's drawn as plain text, with no link made, no markup drawn, and no
/// image or file it names loaded; the only file a card opens is `file`, which kiff/agents made from the body. Nothing in it
/// is acted on. tafs cloud checks every result it serves (`checkedResult`); this Mac reads what's served, and a shape it
/// can't read is a kind it doesn't know: its title and `spoken.short` alone. The cases: kiff/tafs `vectors/taf-result.json`.
struct TafResult: Decodable, Equatable {
    struct Spoken: Equatable { var short: String; var more: String? }
    struct Field: Equatable { var label: String; var value: String }
    /// The long result's file, in Files for everyone on the account (`GET /v1/files/{id}`).
    struct File: Equatable { var id: String; var name: String; var type: String; var size: Int }

    enum Body: Equatable {
        case summary(text: String?, fields: [Field])
        case list(items: [String])
        case table(columns: [String], rows: [[String]])
        /// Kept as a file: `of` is the kind written.
        case file(of: String?, File)
        /// A kind this app doesn't know, or one whose parts don't read: its title and `spoken.short` alone.
        case other
    }

    var kind: String
    var title: String
    var spoken: Spoken
    var body: Body

    /// The kinds this Mac draws; any other is drawn by its title and short line.
    static let kinds: Set<String> = ["summary", "list", "table", "file"]

    private enum Keys: String, CodingKey { case kind, of, title, spoken, body, file }
    private enum SpokenKeys: String, CodingKey { case short, more }
    private enum BodyKeys: String, CodingKey { case text, fields, items, columns, rows }
    private enum FieldKeys: String, CodingKey { case label, value }
    private enum FileKeys: String, CodingKey { case id, name, type, size }

    init(kind: String, title: String, spoken: Spoken, body: Body) {
        self.kind = kind; self.title = title; self.spoken = spoken; self.body = body
    }

    /// Read as served: `title` and `spoken.short` must be there (a result without them isn't one); every other part read
    /// leniently, and a body that doesn't read as its kind's makes the result an unknown kind's, never a half-drawn card.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        title = try c.decode(String.self, forKey: .title)
        let s = try c.nestedContainer(keyedBy: SpokenKeys.self, forKey: .spoken)
        spoken = Spoken(short: try s.decode(String.self, forKey: .short),
                        more: ((try? s.decodeIfPresent(String.self, forKey: .more)) ?? nil).flatMap { $0.isEmpty ? nil : $0 })
        let b = try? c.nestedContainer(keyedBy: BodyKeys.self, forKey: .body)
        switch kind {
        case "summary":
            let text = (try? b?.decodeIfPresent(String.self, forKey: .text)) ?? nil
            var fields: [Field] = []
            if var list = try? b?.nestedUnkeyedContainer(forKey: .fields) {
                while !list.isAtEnd {
                    guard let f = try? list.nestedContainer(keyedBy: FieldKeys.self),
                          let label = try? f.decode(String.self, forKey: .label), let value = try? f.decode(String.self, forKey: .value)
                    else { body = .other; return }
                    fields.append(Field(label: label, value: value))
                }
            }
            body = .summary(text: text, fields: fields)
        case "list":
            guard let items = (try? b?.decode([String].self, forKey: .items)) ?? nil, !items.isEmpty else { body = .other; return }
            body = .list(items: items)
        case "table":
            guard let columns = (try? b?.decode([String].self, forKey: .columns)) ?? nil, !columns.isEmpty,
                  let rows = (try? b?.decode([[String]].self, forKey: .rows)) ?? nil,
                  rows.allSatisfy({ $0.count == columns.count }) else { body = .other; return }
            body = .table(columns: columns, rows: rows)
        case "file":
            guard let f = try? c.nestedContainer(keyedBy: FileKeys.self, forKey: .file),
                  let id = try? f.decode(String.self, forKey: .id), let name = try? f.decode(String.self, forKey: .name),
                  let type = try? f.decode(String.self, forKey: .type), let size = try? f.decode(Int.self, forKey: .size)
            else { body = .other; return }
            body = .file(of: (try? c.decodeIfPresent(String.self, forKey: .of)) ?? nil, File(id: id, name: name, type: type, size: size))
        default:
            body = .other
        }
    }

    /// What ▶ reads, in order, as Linux's `spoken()`: `spoken.short`, then a list's items one by one, or for a file the fixed
    /// line that it's in the chat as a file. Never the title, and never a table cell by cell. `spoken.more` is read only when
    /// the person asks for more.
    func readAloud(asFile: String) -> [String] {
        switch body {
        case .list(let items): return [spoken.short] + items
        case .file: return [spoken.short, asFile]
        default: return [spoken.short]
        }
    }
}

/// One run's item in the taf's chat (tafs cloud's `ThreadResult`): keyed by `result.<run>` and replaced in place, never
/// drawn twice.
struct RunResult: Decodable, Equatable, Identifiable {
    enum State: String, Equatable { case working, waiting, done, stopped }

    var id: String
    var at: String
    var run: String
    /// Where the run came from, in tafs cloud's words ("By Outlook · new email", "Its schedule", "Run now").
    var from: String
    var state: State
    /// Waiting on an app's event (`waits_on: "app"`); otherwise a waiting run waits on the person.
    var waitsOnApp: Bool
    var result: TafResult?
    /// With no result, a done or stopped run's plain answer, and whether it was cut.
    var answer: String?
    var answerCut: Bool
    /// The run's count from its record, in tafs cloud's words and the person's language ("From the Record — done: 1 ·
    /// waiting for you: 2"), on a run that waits or ended (kiff/tafs docs/api.md, "A run's result"). The result is the
    /// taf's own words, so a total it got wrong would read as the run's: it's drawn under the card, never inside them,
    /// and read after the result.
    var counted: String?

    private enum Keys: String, CodingKey {
        case id, at, run, from, state, waitsOn = "waits_on", result, answer, answerCut = "answer_cut", counted
    }

    init(id: String, at: String, run: String, from: String, state: State, waitsOnApp: Bool = false, result: TafResult? = nil,
         answer: String? = nil, answerCut: Bool = false, counted: String? = nil) {
        self.id = id; self.at = at; self.run = run; self.from = from; self.state = state; self.waitsOnApp = waitsOnApp
        self.result = result; self.answer = answer; self.answerCut = answerCut; self.counted = counted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        // An id that isn't a result's, or a state this Mac doesn't know, is no card: left out, as Linux and Android.
        guard id.hasPrefix("result."), let read = State(rawValue: (try? c.decode(String.self, forKey: .state)) ?? "") else {
            throw DecodingError.dataCorruptedError(forKey: .state, in: c, debugDescription: "not a result this Mac reads")
        }
        state = read
        at = (try? c.decode(String.self, forKey: .at)) ?? ""
        run = (try? c.decode(String.self, forKey: .run)) ?? ""
        from = (try? c.decode(String.self, forKey: .from)) ?? ""
        waitsOnApp = ((try? c.decodeIfPresent(String.self, forKey: .waitsOn)) ?? nil) == "app"
        result = (try? c.decodeIfPresent(TafResult.self, forKey: .result)) ?? nil
        // An empty or blank answer is none, as Linux and Android read it.
        answer = ((try? c.decodeIfPresent(String.self, forKey: .answer)) ?? nil).flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        }
        answerCut = ((try? c.decodeIfPresent(Bool.self, forKey: .answerCut)) ?? nil) ?? false
        // A blank count is none, as a blank answer is.
        counted = ((try? c.decodeIfPresent(String.self, forKey: .counted)) ?? nil).flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        }
    }

    /// What ▶ reads for this run: the result's own lines (`TafResult.readAloud`), then the record's count, last.
    func readAloud(asFile: String) -> [String] {
        guard let result else { return [] }
        return result.readAloud(asFile: asFile) + (counted.map { [$0] } ?? [])
    }

    /// The line under the card's title for its state, by catalog key (the words Windows and Linux draw too): nil
    /// when the card has more to show (a result kept, or a plain answer).
    var stateKey: String? {
        guard result == nil else { return nil }
        switch state {
        case .working: return "result.reading"
        case .waiting: return waitsOnApp ? "taf.state.waiting" : "chat.waiting_for_you"
        case .done, .stopped: return answer == nil ? (state == .stopped ? "coach.stopped_part_way_before_finished" : nil) : nil
        }
    }

    /// Whether ▶ reads this run's result: any run with a result that isn't still working, a waiting one included, as
    /// Windows, Linux, Android and the iPhone.
    var readsAloud: Bool { result != nil && state != .working }

    /// A run with nothing to show: done, with neither a result nor an answer. It draws no card at all, as Linux and the
    /// iPhone, never an empty one.
    var drawsNothing: Bool { result == nil && answer == nil && stateKey == nil }

    /// The results as served, one per id: a later item with an id already read replaces it, where it stood.
    static func unique(_ items: [RunResult]) -> [RunResult] {
        var out: [RunResult] = []
        var at: [String: Int] = [:]
        for item in items {
            if let i = at[item.id] { out[i] = item } else { at[item.id] = out.count; out.append(item) }
        }
        return out
    }
}
