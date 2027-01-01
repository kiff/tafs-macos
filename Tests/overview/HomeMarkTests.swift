import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

/// Home's mark of what changed, and each minute's look at it (`HomeMark`), as Windows' `HomeMark`.
let homeMarkTests: [Test] = [
    Test("Home carries its mark of what changed; one it leaves out, or empty, is none") {
        let marked = homePage.replacingOccurrences(of: #""limits":{"text":4000}"#, with: #""limits":{"text":4000},"changed":"m_1""#)
        try expectEqual(try JSONDecoder().decode(Home.Page.self, from: Data(marked.utf8)).changed, "m_1")
        try expectEqual(try JSONDecoder().decode(Home.Page.self, from: Data(homePage.utf8)).changed, nil)
        let empty = homePage.replacingOccurrences(of: #""limits":{"text":4000}"#, with: #""limits":{"text":4000},"changed":"""#)
        try expectEqual(try JSONDecoder().decode(Home.Page.self, from: Data(empty.utf8)).changed, nil)
        let other = homePage.replacingOccurrences(of: #""limits":{"text":4000}"#, with: #""limits":{"text":4000},"changed":7"#)
        try expectEqual(try JSONDecoder().decode(Home.Page.self, from: Data(other.utf8)).changed, nil)
    },
    Test("Home is read again only where the mark moved since the Home held, and nothing is read on an answer that didn't read") {
        let page = { (mark: String?) -> Home.Page in
            let json = mark.map { homePage.replacingOccurrences(of: #""limits":{"text":4000}"#, with: #""limits":{"text":4000},"changed":"\#($0)""#) } ?? homePage
            return try! JSONDecoder().decode(Home.Page.self, from: Data(json.utf8))
        }
        var mark = HomeMark()
        try expect(!mark.asks, "nothing held before Home was read: Home is read as before")
        mark.took(page("m_1"))
        try expect(mark.asks)
        let then = mark.held
        try expect(mark.moved(then: then, answer: Data(#"{"changed":"m_2"}"#.utf8)), "another mark")
        try expect(!mark.moved(then: then, answer: Data(#"{"changed":"m_1"}"#.utf8)), "the same mark")
        try expect(!mark.moved(then: then, answer: nil), "no answer (a 503 changed_unread): neither the same nor another")
        try expect(!mark.moved(then: then, answer: Data(#"{"error":"changed_unread"}"#.utf8)), "an answer with no mark")
        try expect(!mark.moved(then: then, answer: Data(#"{"changed":""}"#.utf8)), "an empty mark")
        // A Home read while the look was on its way makes its answer say nothing.
        mark.took(page("m_2"))
        try expect(!mark.moved(then: then, answer: Data(#"{"changed":"m_3"}"#.utf8)), "a Home read meanwhile")
        // A Home with no mark asks nothing more, and another session's Home isn't this one's.
        mark.took(page(nil))
        try expect(!mark.asks)
        mark.took(page("m_4"))
        mark.forget()
        try expect(!mark.asks && mark.held == nil)
    },
    Test("the mark is asked of tafs cloud on its own route, and only compared") {
        let transport = CannedTransport([(200, #"{"changed":"m_9"}"#)])
        let cloud = CloudClient(transport: transport, session: session, language: "fr")
        let answer = try await cloud.homeChanged()
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/home/changed")
        try expectEqual(HomeMark.mark(answer), "m_9")
    },
]
