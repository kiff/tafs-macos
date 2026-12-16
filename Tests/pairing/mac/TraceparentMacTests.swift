import Foundation

let pairingTraceparentMacTests: [Test] = [
    Test("every request to KIFF and to tafs cloud's stream carries its own traceparent") {
        let read = HTTPRequest(method: "GET", path: "/v1/tafs", headers: ["Authorization": "Bearer tok"])
        let transport = NetworkTransport()
        let first = try transport.urlRequest(read, ignoringCache: false).value(forHTTPHeaderField: Traceparent.header)
        let again = try transport.urlRequest(read, ignoringCache: true).value(forHTTPHeaderField: Traceparent.header)
        try expect(first.map(Traceparent.isWellFormed) == true, "KIFF's request has no traceparent")
        try expect(again.map(Traceparent.isWellFormed) == true, "a read asked again has no traceparent")
        try expect(first != again, "two requests share a trace")
        let stream = try NetworkLineStream().urlRequest(HTTPRequest(method: "POST", path: "/v1/coach", headers: [:]))
        try expect(stream.value(forHTTPHeaderField: Traceparent.header).map(Traceparent.isWellFormed) == true, "the stream has no traceparent")
        for out in [try transport.urlRequest(read, ignoringCache: false), stream] {
            try expect(out.value(forHTTPHeaderField: "tracestate") == nil && out.value(forHTTPHeaderField: "baggage") == nil)
            try expect(!(out.url?.absoluteString ?? "").contains("00-"), "a trace in the URL")
        }
    },
    Test("no request to anyone else's host carries a trace: only the two builders set it") {
        let sources = try FileManager.default.subpathsOfDirectory(atPath: "Sources").filter { $0.hasSuffix(".swift") }
        var setters: [String] = []
        for path in sources where try String(contentsOfFile: "Sources/" + path, encoding: .utf8).contains("Traceparent.make()") {
            setters.append(path)
        }
        try expectEqual(setters.sorted(), ["App/coach/NetworkLineStream.swift", "App/pairing/Network.swift"])
    },
]
