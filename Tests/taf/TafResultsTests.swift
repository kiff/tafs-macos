import Foundation

// A run's result in the taf's chat on the Mac, against the cases every app reads (kiff/tafs `vectors/taf-result.json`, at the
// pin): what tafs cloud serves reads as its kind, with every part the vector names; a result tafs cloud doesn't serve
// (`served: null`) is no card; and the thread's `results` reads one card per id.

private func vector() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/taf-result.json"))
    return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
}

private func read(_ served: Any) throws -> TafResult {
    try JSONDecoder().decode(TafResult.self, from: JSONSerialization.data(withJSONObject: served))
}

let tafResultsTests: [Test] = [
    Test("vectors/taf-result.json: ▶ reads a run's result by the shared rule, every case (read_aloud)") {
        let v = try vector()
        let part = v["read_aloud"] as? [String: Any] ?? [:]
        try expectEqual(part["rule"] as? String, "read_aloud = result present && state != working")
        let cases = part["cases"] as? [[String: Any]] ?? []
        try expectEqual(cases.count, 8)
        let kept = TafResult(kind: "summary", title: "T", spoken: .init(short: "S", more: nil), body: .summary(text: "x", fields: []))
        for c in cases {
            let state = try (RunResult.State(rawValue: c["state"] as? String ?? "")).unwrap("a state the app reads: \(c)")
            let item = RunResult(id: "r1", at: "2026-12-08T17:00:00Z", run: "run_1", from: "taf", state: state,
                                 result: (c["result"] as? Bool) == true ? kept : nil)
            try expect(item.readsAloud == (c["read_aloud"] as? Bool), "\(c["state"] ?? "?"), result \(c["result"] ?? "?"): \(c["why"] ?? "")")
        }
    },
    Test("vectors/taf-result.json: every result tafs cloud serves reads as its kind, with every part, word for word") {
        let v = try vector()
        // A part of the file this runner doesn't read fails it.
        try expectEqual(Set(v.keys), Set(["about", "cases", "read_aloud"]))
        let cases = v["cases"] as? [[String: Any]] ?? []
        try expect(cases.count >= 10, "the vector's cases")
        var served = 0
        for c in cases {
            let name = c["name"] as? String ?? "?"
            try expect(Set(c.keys).isSubset(of: ["name", "kept", "served"]), "\(name): its parts \(c.keys.sorted())")
            guard let s = c["served"] as? [String: Any] else {
                try expect(c["served"] is NSNull, "\(name): served is a result or null")
                continue
            }
            served += 1
            let r = try read(s)
            try expectEqual(r.kind, s["kind"] as? String)
            try expectEqual(r.title, s["title"] as? String)
            let spoken = s["spoken"] as? [String: Any] ?? [:]
            try expectEqual(r.spoken.short, spoken["short"] as? String)
            try expectEqual(r.spoken.more, spoken["more"] as? String)
            let body = s["body"] as? [String: Any] ?? [:]
            switch r.body {
            case .summary(let text, let fields):
                try expectEqual(text, body["text"] as? String)
                let want = (body["fields"] as? [[String: String]] ?? []).map { TafResult.Field(label: $0["label"] ?? "", value: $0["value"] ?? "") }
                try expectEqual(fields, want)
            case .list(let items):
                try expectEqual(items, body["items"] as? [String])
            case .table(let columns, let rows):
                try expectEqual(columns, body["columns"] as? [String])
                try expectEqual(rows, body["rows"] as? [[String]])
            case .file(let of, let file):
                let f = s["file"] as? [String: Any] ?? [:]
                try expectEqual(of, s["of"] as? String)
                try expectEqual(file, TafResult.File(id: f["id"] as? String ?? "", name: f["name"] as? String ?? "",
                                                     type: f["type"] as? String ?? "", size: f["size"] as? Int ?? -1))
            case .other:
                throw Failure(description: "\(name): a kind this Mac draws read as an unknown one")
            }
            try expect(TafResult.kinds.contains(r.kind), "\(name): a kind the Mac draws")
        }
        try expect(served >= 7, "the served cases: \(served)")
    },
    Test("a kind this Mac doesn't know, or a body that doesn't read as its kind, is drawn by its title and short line alone") {
        let unknown = try read(["kind": "hologram", "title": "A new kind", "spoken": ["short": "Something new."], "body": ["x": 1]])
        try expectEqual(unknown.body, .other)
        try expectEqual(unknown.title, "A new kind")
        let ragged = try read(["kind": "table", "title": "Odd", "spoken": ["short": "Two rows."],
                               "body": ["columns": ["A", "B"], "rows": [["1"], ["2", "3"]]]])
        try expectEqual(ragged.body, .other)
        let emptyList = try read(["kind": "list", "title": "None", "spoken": ["short": "Nothing."], "body": ["items": []]])
        try expectEqual(emptyList.body, .other)
    },
    Test("▶ reads the short line, then a list's items or a file's line, never the title or a table's cells; more only when asked for") {
        let v = try vector()
        let cases = v["cases"] as? [[String: Any]] ?? []
        let file = try read(try cases.compactMap { $0["served"] as? [String: Any] }.first { $0["kind"] as? String == "file" }.unwrap("a file case"))
        try expectEqual(file.readAloud(asFile: "In the chat as a file."), [file.spoken.short, "In the chat as a file."])
        let summary = try read(try cases.compactMap { $0["served"] as? [String: Any] }.first { $0["kind"] as? String == "summary" }.unwrap("a summary case"))
        try expectEqual(summary.readAloud(asFile: "x"), [summary.spoken.short])
        // A list: the short line, then each item; a table: the short line alone, never a cell.
        let list = try read(try cases.compactMap { $0["served"] as? [String: Any] }.first { $0["kind"] as? String == "list" }.unwrap("a list case"))
        guard case .list(let items) = list.body else { throw Failure(description: "a list") }
        try expectEqual(list.readAloud(asFile: "x"), [list.spoken.short] + items)
        let table = try read(try cases.compactMap { $0["served"] as? [String: Any] }.first { $0["kind"] as? String == "table" }.unwrap("a table case"))
        try expectEqual(table.readAloud(asFile: "x"), [table.spoken.short])
        try expect(summary.spoken.more != nil, "the summary case has more, read only when asked")
    },
    Test("the thread's results read one card per id, a later item replacing the earlier where it stood; one that doesn't read is left out") {
        let json = #"""
        {"items":[],"working":false,"results":[
          {"id":"result.r1","at":"2026-12-07T09:00:00Z","session":"s","run":"r1","from":"Its schedule","state":"working"},
          {"id":"result.r2","at":"2026-12-07T09:01:00Z","session":"s","run":"r2","from":"Run now","state":"waiting","waits_on":"app"},
          {"no":"id"},
          {"id":"result.r1","at":"2026-12-07T09:00:00Z","session":"s","run":"r1","from":"Its schedule","state":"done",
           "result":{"kind":"list","title":"Mail","spoken":{"short":"Two."},"body":{"items":["a","b"]}}},
          {"id":"result.r3","at":"2026-12-07T09:02:00Z","session":"s","run":"r3","from":"Run now","state":"done","answer":"Plain.","answer_cut":true}
        ]}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
        try expectEqual(page.results.map(\.id), ["result.r1", "result.r2", "result.r3"])
        try expectEqual(page.results[0].state, .done)
        try expectEqual(page.results[0].result?.body, .list(items: ["a", "b"]))
        try expectEqual(page.results[0].stateKey, nil)
        try expectEqual(page.results[1].stateKey, "taf.state.waiting")
        try expectEqual(page.results[2].answer, "Plain.")
        try expect(page.results[2].answerCut, "cut")
        let none = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[],"working":false}"#.utf8))
        try expectEqual(none.results, [])
    },
    Test("a run's record count reads as tafs cloud says it, and ▶ reads it last, after the result; a blank one is none") {
        let json = #"""
        {"items":[],"working":false,"results":[
          {"id":"result.r1","at":"2026-12-07T09:00:00Z","session":"s","run":"r1","from":"Its schedule","state":"waiting",
           "result":{"kind":"list","title":"Refunds","spoken":{"short":"Three refunds went."},"body":{"items":["a","b"]}},
           "counted":"From the Record — done: 1 · waiting for you: 2"},
          {"id":"result.r2","at":"2026-12-07T09:01:00Z","session":"s","run":"r2","from":"Run now","state":"done",
           "result":{"kind":"summary","title":"Mail","spoken":{"short":"Two."},"body":{"text":"Two."}},"counted":"  "},
          {"id":"result.r3","at":"2026-12-07T09:02:00Z","session":"s","run":"r3","from":"Run now","state":"working"}
        ]}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
        try expectEqual(page.results[0].counted, "From the Record — done: 1 · waiting for you: 2")
        try expectEqual(page.results[0].readAloud(asFile: "x"), ["Three refunds went.", "a", "b", "From the Record — done: 1 · waiting for you: 2"])
        try expectEqual(page.results[1].counted, nil)
        try expectEqual(page.results[1].readAloud(asFile: "x"), ["Two."])
        try expectEqual(page.results[2].counted, nil)
        try expectEqual(page.results[2].readAloud(asFile: "x"), [])
    },
    Test("a card's line for its state is tafs cloud's catalog key; an unknown state or a blank answer draws nothing") {
        try expectEqual(RunResult(id: "a", at: "", run: "r", from: "", state: .working).stateKey, "result.reading")
        try expectEqual(RunResult(id: "a", at: "", run: "r", from: "", state: .waiting).stateKey, "chat.waiting_for_you")
        try expectEqual(RunResult(id: "a", at: "", run: "r", from: "", state: .stopped).stateKey, "coach.stopped_part_way_before_finished")
        try expectEqual(RunResult(id: "a", at: "", run: "r", from: "", state: .stopped, answer: "x").stateKey, nil)
        // ▶ on every run with a result but a working one, a waiting one included (the four other apps' rule).
        let kept = TafResult(kind: "summary", title: "T", spoken: .init(short: "S", more: nil), body: .summary(text: nil, fields: []))
        for (state, reads) in [(RunResult.State.working, false), (.waiting, true), (.done, true), (.stopped, true)] {
            try expectEqual(RunResult(id: "a", at: "", run: "r", from: "", state: state, result: kept).readsAloud, reads)
        }
        try expect(!RunResult(id: "a", at: "", run: "r", from: "", state: .done, answer: "x").readsAloud, "no result, no ▶")
        // A done run with neither a result nor an answer draws no card; every other state, an answer or a result does.
        try expect(RunResult(id: "a", at: "", run: "r", from: "", state: .done).drawsNothing, "done with nothing: no card")
        try expect(!RunResult(id: "a", at: "", run: "r", from: "", state: .done, answer: "x").drawsNothing, "an answer")
        try expect(!RunResult(id: "a", at: "", run: "r", from: "", state: .stopped).drawsNothing, "stopped says so")
        for state in [RunResult.State.working, .waiting] {
            try expect(!RunResult(id: "a", at: "", run: "r", from: "", state: state).drawsNothing, "\(state)")
        }
        // A state this Mac doesn't know, or an id that isn't a result's, is left out of the thread, never drawn as reading.
        let odd = #"""
        {"items":[],"working":false,"results":[
          {"id":"result.x","at":"","run":"x","from":"","state":"teleporting"},
          {"id":"other.y","at":"","run":"y","from":"","state":"done","answer":"Hi."},
          {"id":"result.z","at":"","run":"z","from":"","state":"done","answer":"   "},
          {"id":"result.w","at":"","run":"w","from":"","state":"done","answer":"Kept."}
        ]}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(odd.utf8))
        try expectEqual(page.results.map(\.id), ["result.z", "result.w"])
        // A blank answer is none: that done run has nothing to show, so it draws no card.
        try expectEqual(page.results[0].answer, nil)
        try expect(page.results[0].drawsNothing, "a blank answer draws no card")
        // Every key the card shows is in the shared catalog, in English and Arabic.
        for language in ["en", "ar"] {
            let words = try Words(language: language, folder: URL(fileURLWithPath: ".shared/app/strings"))
            for key in ["result.reading", "taf.state.waiting", "chat.waiting_for_you", "coach.stopped_part_way_before_finished",
                        "result.read_aloud", "result.want_more", "result.in_chat_as_file", "result.kind.summary", "result.kind.list",
                        "result.kind.table", "result.kind.file"] {
                try expect(words(key) != key, "\(language): \(key)")
            }
        }
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
