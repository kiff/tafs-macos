import Foundation

/// A transport that answers one read with headers, and records what it was asked.
private final class HeaderTransport: Transport, @unchecked Sendable {
    let answer: (status: Int, body: Data, headers: [String: String])
    var asked: [(request: HTTPRequest, named: [String])] = []
    init(_ status: Int, _ body: Data, _ headers: [String: String]) { answer = (status, body, headers) }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) { (answer.status, answer.body) }
    func read(_ request: HTTPRequest, headers named: [String]) async throws -> (status: Int, body: Data, headers: [String: String]) {
        asked.append((request, named))
        return answer
    }
}

private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 1, count: 60)
private func read(_ status: Int, _ type: String?, step: String? = nil, at: String? = nil, _ body: Data) -> RunWatchFrame? {
    RunWatchFrame.read(status: status, contentType: type, step: step, at: at, body: body)
}

let runWatchTests: [Test] = [
    Test("a watch's picture comes with planque's step words and time; with none sent, it still shows, with no words") {
        let step = Data("step 1 of 2: https://shop.example/cart".utf8).base64EncodedString()
        try expectEqual(read(200, "image/jpeg", step: step, at: "2026-12-03T21:30:00Z", jpeg),
                        .picture(jpeg, step: "step 1 of 2: https://shop.example/cart", at: ISO8601DateFormatter().date(from: "2026-12-03T21:30:00Z")))
        try expectEqual(read(200, "image/jpeg", jpeg), .picture(jpeg, step: "", at: nil))
    },
    Test("a watch never shows what isn't a JPEG, holds one too big, and reads planque's held, idle and ended answers") {
        try expectEqual(read(200, "image/jpeg", Data("<html>".utf8)), nil)
        try expectEqual(read(200, "image/png", jpeg), nil)
        try expectEqual(read(200, "image/jpeg", Data([0xFF, 0xD8]) + Data(repeating: 0, count: RunWatchFrame.largest)), .held(why: "look_too_big", step: nil))
        try expectEqual(read(200, "application/json", Data(#"{"held":"look_payment","step":"Pay"}"#.utf8)), .held(why: "look_payment", step: "Pay"))
        try expectEqual(read(200, "application/json", Data(#"{"idle":true}"#.utf8)), .idle)
        try expectEqual(read(200, "application/json", Data(#"{"ended":true}"#.utf8)), .ended)
        try expectEqual(read(404, nil, Data()), .ended)
        try expectEqual(read(500, nil, Data()), nil)
    },
    Test("only planque's own /browser/watch/{token} is a watch link: another host, path, query or fragment is refused") {
        let planque = PlanqueClient()
        try expect(planque.ownsWatchLink(URL(string: "https://planque.kiff.dev/browser/watch/tok_1")!), "planque's own")
        for bad in ["https://evil.example/browser/watch/tok_1", "http://planque.kiff.dev/browser/watch/tok_1",
                    "https://planque.kiff.dev/browser/watch/tok_1?x=1", "https://planque.kiff.dev/browser/watch/tok_1#f",
                    "https://planque.kiff.dev/browser/watch/", "https://planque.kiff.dev/oauth/pick"] {
            try expect(!planque.ownsWatchLink(URL(string: bad)!), bad)
        }
        try expectEqual(planque.watchLink(Data(#"{"watch":"https://planque.kiff.dev/browser/watch/tok_1"}"#.utf8)),
                        URL(string: "https://planque.kiff.dev/browser/watch/tok_1"))
        try expectEqual(planque.watchLink(Data(#"{"watch":"https://evil.example/browser/watch/tok_1"}"#.utf8)), nil)
    },
    Test("asking for a watch is one POST of {} under the grant, signed once by the device key", awaiting: {
        let transport = CannedTransport([(200, #"{"watch":"https://planque.kiff.dev/browser/watch/tok_1"}"#)])
        let planque = PlanqueClient()
        planque.tenant = "t_01"
        planque.deviceID = "dev_9"
        planque.transport = transport
        var signed = 0
        let data = try await planque.routine(.startWatch(grant: "g 1"), by: .approvalKey({ _ in signed += 1; return "SIG" }))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/accounts/t_01/grants/g%201/watch"])
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), "{}")
        try expectEqual(signed, 1)
        try expectEqual(planque.watchLink(data), URL(string: "https://planque.kiff.dev/browser/watch/tok_1"))
    }),
    Test("a poll is an unsigned GET of {link}/frame that reads Content-Type, Watch-Step and Watch-At; a link not planque's isn't read", awaiting: {
        let step = Data("Reading the results".utf8).base64EncodedString()
        let transport = HeaderTransport(200, jpeg, ["Content-Type": "image/jpeg", "Watch-Step": step])
        let planque = PlanqueClient()
        planque.transport = transport
        let frame = try await planque.watchFrame(URL(string: "https://planque.kiff.dev/browser/watch/tok_1")!)
        try expectEqual(frame, .picture(jpeg, step: "Reading the results", at: nil))
        try expectEqual(transport.asked.map { $0.request.method + " " + $0.request.path }, ["GET /browser/watch/tok_1/frame"])
        try expectEqual(transport.asked[0].request.headers["Planque-Device-Signature"], nil)
        try expectEqual(transport.asked[0].named, ["Content-Type", "Watch-Step", "Watch-At"])
        let elsewhere = try await planque.watchFrame(URL(string: "https://evil.example/browser/watch/tok_1")!)
        try expectEqual(elsewhere, .ended)
        try expectEqual(transport.asked.count, 1)
    }),
    Test("an answer that isn't planque's is a failed poll, not a frame", awaiting: {
        let planque = PlanqueClient()
        planque.transport = HeaderTransport(500, Data(), [:])
        do {
            _ = try await planque.watchFrame(URL(string: "https://planque.kiff.dev/browser/watch/tok_1")!)
            throw Failure(description: "read as a frame")
        } catch PlanqueClient.PlanqueError.server(let status, _, _) {
            try expectEqual(status, 500)
        }
    }),
]
