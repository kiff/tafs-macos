import Foundation

/// A door Coach drafted for a taf, as tafs cloud keeps it (`GET /v1/tafs/{taf}/doors/drafts/{id}`), as the iPad's
/// `TafsCloud.DoorDraft`: what another application could hand the taf, read to be drawn, and approved on this Mac's
/// security key (`KeyAct.addDraftedAPIDoor`): its `body`, canonical (RFC 8785), is what's signed and sent, and the
/// approval's answer holds the door's first key, shown once (`IssuedKeySheet`).
struct DoorDraft: Equatable {
    /// One field the application sends: its name, and for a choice, its values.
    struct Field: Decodable, Equatable {
        let name: String
        let type: String
        var values: [String]? = nil
    }

    let id: String
    /// The application's name, the fields it sends, what the taf does with them, what it gets back, and whether the
    /// taf may answer in its own words.
    let name: String
    let fields: [Field]
    let job: String
    let outcomes: [String]
    let text: Bool
    /// tafs cloud's `body`, canonical (RFC 8785, the iPad's `JCS`): the exact bytes the approval signs and sends.
    var body = Data()

    /// Read from tafs cloud's answer, as the iPad's `DoorDraft.read`: nil for one with no draft, one that isn't an API
    /// door's, or a draft with no name or job. What's signed is the whole `body`, so it's drawn whole: a field that
    /// doesn't read, or a key the drawing doesn't know (`signedKeys`), makes the draft one that can't be drawn, never a
    /// draft drawn with less than it signs.
    static func read(_ data: Data) throws -> DoorDraft? {
        struct Lenient<Item: Decodable>: Decodable {
            let value: Item?
            init(from decoder: Decoder) throws { value = try? Item(from: decoder) }
        }
        struct Raw: Decodable {
            let name: String?
            let fields: [Lenient<Field>]?
            let job: String?
            let outcomes: [String]?
            let text: Bool?
        }
        struct Body: Decodable {
            let kind: String?
            let draft: Raw?
        }
        struct Answer: Decodable {
            let id: String?
            let body: Body?
            enum CodingKeys: String, CodingKey { case id = "draft_id", body }
        }
        guard drawsWhole(data) else { return nil }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard let id = answer.id, answer.body?.kind == "api", let raw = answer.body?.draft else { return nil }
        let name = raw.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let job = raw.job?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, !job.isEmpty else { return nil }
        // The body as tafs cloud gave it, canonical: "the apps sign and send exactly this draft".
        guard let bodyValue = try JCS.parse(data)["body"], case .object = bodyValue else { return nil }
        return DoorDraft(id: id, name: name, fields: (raw.fields ?? []).compactMap(\.value), job: job,
                         outcomes: raw.outcomes ?? [], text: raw.text ?? false, body: try JCS.canonical(bodyValue))
    }

    /// The keys a drafted door's signed `body` may carry, by object, and a field's types: kiff/tafs
    /// `vectors/door-draft-keys.json` lists the same, and its cases are this app's (the iPhone and Android read it too).
    static let signedKeys: [String: Set<String>] = [
        "body": ["kind", "draft_id", "draft"],
        "draft": ["name", "fields", "job", "outcomes", "text"],
        "field": ["name", "type", "max", "values"],
    ]
    static let fieldTypes: Set<String> = ["string", "number", "boolean", "enum"]

    /// Whether everything in the answer's `body` is drawn, as the shared vector says: only its keys (a key present with
    /// null is still a key); an API door's; a `draft_id`, if any, naming the draft read; a name and a job that aren't
    /// blank; fields a list of objects, each named, of a known type, with `max` (a positive whole number) on a string
    /// only and `values` (text, at least one, required) on an enum only; outcomes text; `text` true or false. What's drawn is read
    /// from `body`, never from the copy beside it.
    static func drawsWhole(_ data: Data) -> Bool {
        // Read through JCS, which keeps JSON's own types (a `true` is never a 1), the same on every platform.
        guard let top = try? JCS.parse(data), case .object(let answer) = top, case .object(let body)? = answer["body"],
              case .object(let draft)? = body["draft"] else { return false }
        func only(_ o: [String: JCS.Value], _ kind: String) -> Bool { Set(o.keys).isSubset(of: signedKeys[kind] ?? []) }
        func text(_ v: JCS.Value?) -> String? { if case .string(let s)? = v { return s } else { return nil } }
        func blank(_ v: JCS.Value?) -> Bool { (text(v) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func texts(_ v: JCS.Value?) -> Bool {
            guard case .array(let all)? = v else { return false }
            return all.allSatisfy { if case .string = $0 { return true } else { return false } }
        }
        func wholePositive(_ v: JCS.Value?) -> Bool {
            guard case .number(let literal)? = v, let d = Double(literal) else { return false }
            return d >= 1 && d == d.rounded() && d <= Double(Int32.max)
        }

        guard only(body, "body"), text(body["kind"]) == "api", only(draft, "draft") else { return false }
        if body.keys.contains("draft_id") {
            guard let named = text(body["draft_id"]), named == text(answer["draft_id"]) else { return false }
        }
        guard !blank(draft["name"]), !blank(draft["job"]) else { return false }
        if draft.keys.contains("fields") {
            guard case .array(let list)? = draft["fields"] else { return false }
            for item in list {
                guard case .object(let f) = item, only(f, "field"), !blank(f["name"]),
                      let type = text(f["type"]), fieldTypes.contains(type) else { return false }
                if f.keys.contains("max") { guard type == "string", wholePositive(f["max"]) else { return false } }
                if type == "enum" {
                    // At least one value: an enum with none offers nothing to choose.
                    guard texts(f["values"]), case .array(let values)? = f["values"], !values.isEmpty else { return false }
                } else if f.keys.contains("values") {
                    return false
                }
            }
        }
        if draft.keys.contains("outcomes") { guard texts(draft["outcomes"]) else { return false } }
        if draft.keys.contains("text") { guard case .bool? = draft["text"] else { return false } }
        return true
    }

    /// A field as the iPad's `APIDoorText.field`: its name, then its values, else its type.
    static func line(_ field: Field) -> String {
        if let values = field.values, !values.isEmpty { return field.name + " · " + values.joined(separator: " | ") }
        return field.name + " · " + field.type
    }

    /// tafs cloud refused the read because a door was already made from this draft (410 `draft_used`), as the
    /// iPad's `isUsed`: its words then say so, in the ok colour, since nothing went wrong.
    static func isUsed(_ error: Error) -> Bool {
        (error as? CloudRefusal)?.code == "draft_used"
    }
}

extension CloudClient {
    /// Reads a draft Coach made, as the iPad's `doorDraft(_:draft:)`; nil when tafs cloud's answer holds none this app
    /// can draw. Read only.
    func doorDraft(of taf: String, draft: String) async throws -> DoorDraft? {
        try DoorDraft.read(try await read("/v1/tafs/\(Self.escaped(taf))/doors/drafts/\(Self.escaped(draft))", saying: true))
    }
}
