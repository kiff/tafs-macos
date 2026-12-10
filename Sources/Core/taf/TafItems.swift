import Foundation

/// A taf's item (kiff/tafs `contracts/taf-item.json`): what a taf made and keeps up to date, as tafs cloud serves it to
/// every app (`served`). The Mac draws it with one generic card and decides nothing: every word and every value's
/// `display` comes in the viewer's language, and nothing here formats a value or reads `kind` or `look` to pick a
/// drawing (the contract's "no kind switch"; `TafItemsTests` checks it on the sources).
struct TafItem: Decodable, Equatable, Identifiable {
    /// A line and whose words it is: `taf` (the taf's own), `them` (words the taf quoted from someone else, drawn as a
    /// quotation) or `tafs` (tafs cloud's own word).
    struct Said: Decodable, Equatable {
        let text: String
        let by: String
        /// Words the taf quoted from someone outside: drawn as a quotation, never in a state's place.
        var quoted: Bool { by == "them" }
    }

    struct State: Decodable, Equatable {
        let code: String
        var label: String? = nil
        let tone: String
        var note: Said? = nil
    }

    /// A labelled value: tafs cloud's `display` is drawn exactly as served, never formatted here.
    struct Value: Decodable, Equatable {
        let label: Said
        let display: String
        var by: String? = nil
        /// tafs cloud's mark on the facts a card shows (`card: true`, the first four); the rest show once it's opened.
        var card: Bool? = nil
    }

    struct Step: Decodable, Equatable {
        let text: String
        let by: String
        let state: State
        var atDisplay: String? = nil
        /// tafs cloud's mark on the step under way (`current: true`): the first not done, none once all are.
        var current: Bool? = nil
        enum CodingKeys: String, CodingKey { case text, by, state, atDisplay = "at_display", current }
    }

    struct Link: Decodable, Equatable {
        let text: String
        let host: String
        let url: String
    }

    /// A producer's action (a case's, a purchase's), from tafs cloud's own list: a taf's item never has one, and an id
    /// this app doesn't know draws no button (`TafItem.drawnActions`).
    struct Action: Decodable, Equatable {
        let id: String
        let label: String
        var signed: Bool? = nil
    }

    struct Open: Decodable, Equatable {
        let route: String
        let id: String
    }

    /// What the item shows under its facts: plain text, a small table, or a picture the taf produced (read through
    /// tafs cloud's preview route). One this app doesn't know is drawn as nothing.
    enum Preview: Equatable {
        case text(Said)
        case table(columns: [String], rows: [[String]], by: String)
        case picture(src: String, alt: String)
        case unknown
    }

    let id: String
    let kind: String
    let kindLabel: Said
    let icon: String
    var look: String? = nil
    let taf: String
    let at: String
    let updatedAt: String
    let version: Int
    let title: Said
    let state: State
    let sourceLine: String
    var headline: Value? = nil
    var facts: [Value] = []
    var preview: Preview? = nil
    var steps: [Step] = []
    var stepsLine: String? = nil
    var links: [Link] = []
    var actions: [Action] = []
    let open: Open

    enum CodingKeys: String, CodingKey {
        case id, kind, kindLabel = "kind_label", icon, look, taf, at, updatedAt = "updated_at", version, title, state, source
        case headline, facts, preview, steps, stepsLine = "steps_line", links, actions, open
    }

    private struct Version: Decodable { let n: Int }
    private struct Source: Decodable { let line: String }
    private struct RawPreview: Decodable {
        let type: String
        var text: String? = nil
        var by: String? = nil
        var columns: [String]? = nil
        var rows: [[String]]? = nil
        var src: String? = nil
        var alt: String? = nil
    }

    /// As tafs cloud serves one item: a list it leaves out is empty, and a preview of a type this app doesn't know reads
    /// as unknown, never a failed read.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        kindLabel = try c.decode(Said.self, forKey: .kindLabel)
        icon = try c.decode(String.self, forKey: .icon)
        look = try c.decodeIfPresent(String.self, forKey: .look)
        taf = try c.decode(String.self, forKey: .taf)
        at = try c.decode(String.self, forKey: .at)
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
        version = try c.decode(Version.self, forKey: .version).n
        title = try c.decode(Said.self, forKey: .title)
        state = try c.decode(State.self, forKey: .state)
        sourceLine = try c.decode(Source.self, forKey: .source).line
        headline = try c.decodeIfPresent(Value.self, forKey: .headline)
        facts = try c.decodeIfPresent([Value].self, forKey: .facts) ?? []
        if let raw = try? c.decodeIfPresent(RawPreview.self, forKey: .preview) {
            switch raw.type {
            case "text" where raw.text != nil: preview = .text(Said(text: raw.text ?? "", by: raw.by ?? "taf"))
            case "table" where raw.columns != nil: preview = .table(columns: raw.columns ?? [], rows: raw.rows ?? [], by: raw.by ?? "taf")
            case "image", "chart": preview = raw.src.map { .picture(src: $0, alt: raw.alt ?? "") } ?? .unknown
            default: preview = .unknown
            }
        }
        steps = try c.decodeIfPresent([Step].self, forKey: .steps) ?? []
        stepsLine = try c.decodeIfPresent(String.self, forKey: .stepsLine)
        links = try c.decodeIfPresent([Link].self, forKey: .links) ?? []
        actions = try c.decodeIfPresent([Action].self, forKey: .actions) ?? []
        open = try c.decode(Open.self, forKey: .open)
    }

    /// The icons the contract names (`icons`); any other is drawn as `item`, the generic card's fallback.
    static let icons: Set<String> = ["item", "receipt", "cart", "plane", "train", "car", "bed", "calendar", "clock", "document",
                                     "signature", "person", "people", "chat", "mail", "phone", "ticket", "chart", "image",
                                     "money", "box", "truck", "pin", "star", "bell", "check", "flag", "tag", "link", "folder"]
    /// The tones the contract names (`tones`); any other is drawn as `neutral`.
    static let tones: Set<String> = ["done", "waiting_on_you", "in_progress", "failed", "neutral"]

    /// The icon this card draws: the served one when the contract names it, else the fallback.
    var drawnIcon: String { Self.icons.contains(icon) ? icon : "item" }
    /// The state's tone this card draws: the served one when the contract names it, else the fallback.
    var drawnTone: String { Self.drawnTone(state.tone) }
    static func drawnTone(_ tone: String) -> String { tones.contains(tone) ? tone : "neutral" }

    /// The action ids this app answers. None yet: a taf's item never carries one, and a producer's (a case's) is
    /// answered on its own screen, which the item opens. An id outside this list draws no button.
    static let knownActions: Set<String> = []
    var drawnActions: [Action] { actions.filter { Self.knownActions.contains($0.id) } }
}

/// One page of a taf's items, newest first, as tafs cloud orders them.
struct TafItemPage: Decodable, Equatable {
    var items: [TafItem] = []
    var next: String? = nil

    /// What More leaves drawn, and the cursor after it: the next page's items after those drawn, leaving out an id already
    /// drawn (or repeated in the page), since items come newest change first and one changed between the reads can come
    /// back. A page that couldn't be read (`read` nil) keeps what's drawn and its cursor, so More stays to click again.
    static func more(drawn: [TafItem], next: String?, read: TafItemPage?) -> (items: [TafItem], next: String?) {
        guard let read else { return (drawn, next) }
        var seen = Set(drawn.map(\.id))
        let added = read.items.filter { seen.insert($0.id).inserted }
        return (drawn + added, read.next)
    }

    enum CodingKeys: String, CodingKey { case items, next }
    init(items: [TafItem] = [], next: String? = nil) { self.items = items; self.next = next }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([TafItem].self, forKey: .items) ?? []
        next = try c.decodeIfPresent(String.self, forKey: .next)
    }
}

extension CloudClient {
    func itemsPath(_ taf: String) -> String { "/v1/tafs/\(Self.escaped(taf))/items" }

    /// A taf's items, one page. Where tafs cloud doesn't keep items (its switch off, an older tafs cloud) the route is
    /// 404, read here as no items: the taf's screens draw as before.
    func items(_ taf: String, after cursor: String? = nil) async throws -> TafItemPage {
        let path = itemsPath(taf) + (cursor.map { "?cursor=\(Self.escaped($0))" } ?? "")
        do {
            return try await get(path)
        } catch KIFFError.refused(status: 404, code: _) {
            return TafItemPage()
        }
    }
}

/// What the generic card draws, in order, made from a served item and nothing else: the one place an item becomes the
/// card's parts. `kind` and `look` are never read here, so any two items that differ only there draw the same.
struct TafItemCard: Equatable {
    let icon: String
    let tone: String
    let kindLabel: TafItem.Said
    let title: TafItem.Said
    let stateLabel: String?
    let note: TafItem.Said?
    let source: String
    let headline: TafItem.Value?
    let facts: [TafItem.Value]
    let preview: TafItem.Preview?
    let steps: [TafItem.Step]
    let stepsLine: String?
    let links: [TafItem.Link]
    let actions: [TafItem.Action]

    /// The facts the card shows: those tafs cloud marks `card`, or every fact while it marks none (as before the mark).
    /// The opened item shows `facts`, all of them.
    var cardFacts: [TafItem.Value] { facts.contains { $0.card == true } ? facts.filter { $0.card == true } : facts }
    /// The step under way, as tafs cloud marks it; none when it marks none. The app never picks one.
    var currentStep: TafItem.Step? { steps.first { $0.current == true } }
    /// An item waiting on the person (its state's tone `waiting_on_you`) outlines its card.
    var waiting: Bool { tone == "waiting_on_you" }
    /// The steps bar's line: tafs cloud's `steps_line`, then the step it marks under way, each through `served`; nil
    /// when it serves neither.
    func barLine(served: (String) -> String) -> String? {
        let parts = [stepsLine.map(served), currentStep.map { served($0.text) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A value's `display` as the card draws it: exactly as served, its direction marks inside the line kept, with only
    /// the one-mark-per-paragraph rule on top (`Words.drawn`, contracts/flows/rtl-lines.json). Never `served`, which would
    /// take out the marks tafs cloud put inside a date or an amount ("15/12/2026", "42.00 €") and draw its parts in
    /// another order than every other app.
    static func display(_ value: String, rightToLeft: Bool) -> String { Words.drawn(value, rightToLeft: rightToLeft) }

    init(_ item: TafItem) {
        icon = item.drawnIcon
        tone = item.drawnTone
        kindLabel = item.kindLabel
        title = item.title
        stateLabel = item.state.label
        note = item.state.note
        source = item.sourceLine
        headline = item.headline
        facts = item.facts
        preview = item.preview == .unknown ? nil : item.preview
        steps = item.steps
        stepsLine = item.stepsLine
        links = item.links
        actions = item.drawnActions
    }
}
