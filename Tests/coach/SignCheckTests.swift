import Foundation

/// Shown = signed, against the table every app reads (kiff/tafs `vectors/sign-check.json`, at the pin), as the iPhone's
/// `SignCheckVectorTests` and Android's `SignCheckVectorTest`: each row's exact draft bytes, KIFF's answer to this Mac's own
/// preview of them (null: it failed) and the step's agent, and what `SignCheck.draft` must say. Until the pin carries the
/// table, these pass with nothing to read; from the pin that has it, every row is read. The table's rows whose draft
/// carries `replaces` (tafs cloud's built Cards, which this Mac doesn't sign) are refused as a key a draft doesn't have.
let coachSignCheckVectorTests: [Test] = [
    Test("vectors/sign-check.json: every row is answered as the table says, and every refusal is in it") {
        let url = URL(fileURLWithPath: ".shared/vectors/sign-check.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        try expectEqual(Set(vector?.keys.map { $0 } ?? []), Set(["about", "rows"]))
        let rows = vector?["rows"] as? [[String: Any]] ?? []
        try expect(rows.count >= 30, "the table has its rows: \(rows.count)")
        for row in rows {
            let name = row["name"] as? String ?? "?"
            guard let draft = row["draft"] as? String, let agent = row["agent"] as? String, let want = row["out"] as? [String: Any] else {
                throw Failure(description: "\(name): a row this reader can't read")
            }
            // The draft is the exact bytes to sign; KIFF's preview is read as JSON, so any writing of it is the same answer.
            let preview: Data? = try (row["preview"] as? [String: Any]).map { try JSONSerialization.data(withJSONObject: $0) }
            let got = SignCheck.draft(Data(draft.utf8), preview: preview, expected: .init(agent: agent))
            if draft.contains("\"replaces\"") {
                try expect(got == .refuse(why: "keys"), "\(name): \(got)")
            } else if let lines = want["sign"] as? [[String]] {
                try expect(got == .sign(lines: lines), "\(name): \(got)")
            } else if let why = want["refuse"] as? String {
                try expect(got == .refuse(why: why), "\(name): \(got)")
            } else {
                throw Failure(description: "\(name): an out this reader can't read")
            }
        }
        let said = Set(rows.filter { !(($0["draft"] as? String) ?? "").contains("\"replaces\"") }
            .compactMap { ($0["out"] as? [String: Any])?["refuse"] as? String })
        try expectEqual(said, Set(["canonical", "preview", "keys", "agent", "digest", "unworded"]))
        try expect(rows.contains { ($0["out"] as? [String: Any])?["sign"] != nil }, "it signs too")
    },
    Test("a Setup step's Card whose preview lines all draw nothing is unworded, and never signed; one inside a line keeps it") {
        func must<T>(_ value: T?, _ what: String) throws -> T {
            guard let value else { throw Failure(description: "the table has no \(what)") }
            return value
        }
        let url = URL(fileURLWithPath: ".shared/vectors/sign-check.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let rows = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["rows"] as? [[String: Any]] ?? []
        let signs = try must(rows.first { ($0["out"] as? [String: Any])?["sign"] != nil }, "a row that signs")
        let draft = try must(signs["draft"] as? String, "its draft")
        let agent = try must(signs["agent"] as? String, "its agent")
        var preview = try must(signs["preview"] as? [String: Any], "its preview")
        let cards = try must(preview["cards"] as? [[String: Any]], "its cards")
        func check(_ lines: [String]) throws -> SignCheck.Out {
            preview["cards"] = cards.map { card -> [String: Any] in var c = card; c["lines"] = lines; return c }
            return SignCheck.draft(Data(draft.utf8), preview: try JSONSerialization.data(withJSONObject: preview), expected: .init(agent: agent))
        }
        try expect(try check(["\u{200B}"]) == .refuse(why: "unworded"), "a zero-width space alone")
        try expect(try check(["\u{2060}\u{FEFF}", " \u{00AD}\u{200E}"]) == .refuse(why: "unworded"), "only hidden characters, spaces and a direction mark")
        let inside = "Refund a pay\u{200B}ment: up to €100.00 each"
        try expect(try check([inside, "\u{200B}"]) == .sign(lines: Array(repeating: [inside], count: cards.count)), "one inside a line keeps it; the empty one goes")
    },
]
