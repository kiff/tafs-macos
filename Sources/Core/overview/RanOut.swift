import Foundation

/// A question that ran out, as Home lists it (`ran_out` on `GET /v1/home?can=ran_out`, docs/api.md "A question that ran out"), as the
/// iPhone's `RanOut`: a call KIFF held whose person didn't answer in time, closed with nothing done. Drawn in the taf's own chat for its
/// week, never in Needs you (design/a-question-that-ran-out-mockup, 29 December): what the question showed, under the app's own
/// "Nothing was paid." or "Nothing was done.", and never as something about to happen. One that doesn't read whole is left out.
struct RanOut: Decodable, Equatable, Identifiable {
    let id: String
    let taf: Taf
    /// The call by its name, in KIFF's words.
    let title: String
    /// KIFF's own words for how much, where it held a sum.
    let amount: String?
    /// What the taf said the call was for, drawn as the taf's.
    let about: String?
    let asked: Date
    let ranOut: Date
    /// Which line says what didn't happen: a call that moves money, "Nothing was paid."; any other, "Nothing was done.".
    let nothing: Nothing

    enum Nothing: String { case paid, done }
    struct Taf: Decodable, Equatable { let id: String; let name: String }

    enum CodingKeys: String, CodingKey { case id, taf, title, amount, about, asked, ranOut = "ran_out", nothing }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String {
            let s = try c.decode(String.self, forKey: key).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "blank") }
            return s
        }
        func optional(_ key: CodingKeys) -> String? {
            let s = ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return s.flatMap { $0.isEmpty ? nil : $0 }
        }
        id = try text(.id)
        taf = try c.decode(Taf.self, forKey: .taf)
        guard !taf.id.isEmpty, !taf.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .taf, in: c, debugDescription: "no taf")
        }
        title = try text(.title)
        amount = optional(.amount)
        about = optional(.about)
        asked = try c.decode(Date.self, forKey: .asked)
        ranOut = try c.decode(Date.self, forKey: .ranOut)
        // A word this app doesn't know keeps the row: "Nothing was done." is true of any question that ran out.
        nothing = ((try? c.decodeIfPresent(String.self, forKey: .nothing)) ?? nil).flatMap(Nothing.init(rawValue:)) ?? .done
    }

    /// Its line of what didn't happen, from the shared words.
    var nothingKey: String { nothing == .paid ? "needs_you.ran_out.nothing_paid" : "needs_you.ran_out.nothing_done" }

    /// Home's list, each read on its own, each once by its id.
    static func list<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [RanOut] {
        var seen = Set<String>()
        return (((try? c.decodeIfPresent([LenientRanOut].self, forKey: key)) ?? nil) ?? []).compactMap(\.item).filter { seen.insert($0.id).inserted }
    }
}

/// One row of Home's list read on its own: one that doesn't read is nil, never the whole list.
private struct LenientRanOut: Decodable {
    let item: RanOut?
    init(from decoder: Decoder) throws { item = try? RanOut(from: decoder) }
}

extension CloudClient {
    /// Do it now (`POST /v1/tafs/{taf}/holds/{id}/again`): the person's own message to that taf, in a chat of its own, to do that one
    /// piece of work with what's true now. It answers nothing and approves nothing: KIFF decides each call anew.
    struct RanOutAgain: Decodable, Equatable { let session: String; let run: String? }

    func ranOutAgain(taf: String, id: String) async throws -> RanOutAgain {
        try decoded(try await post("/v1/tafs/\(Self.escaped(taf))/holds/\(Self.escaped(id))/again", body: [String: String]()))
    }

    /// Leave it (`POST …/leave`): the question is set aside, once for the whole account.
    func ranOutLeave(taf: String, id: String) async throws {
        _ = try await post("/v1/tafs/\(Self.escaped(taf))/holds/\(Self.escaped(id))/leave", body: [String: String]())
    }
}
