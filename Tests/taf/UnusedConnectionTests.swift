import Foundation

/// A connection no version of the taf uses (tafs docs/api.md, "A connection no version uses"): tafs cloud's line, its
/// Disconnect and the confirmation's words on the Setup row; at Disconnect, tafs cloud's check first, then the usual
/// disconnect at planque.
private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

private let unused = #"{"words":"No version of Unpaid Qonto invoices uses this connection.","remove":"Disconnect","confirm":{"title":"Disconnect Qonto from Unpaid Qonto invoices?","body":"The taf keeps working: no version uses it."}}"#

private func row(_ id: String, _ extra: String = "") throws -> TafSetup.Connection {
    try JSONDecoder().decode(TafSetup.Connection.self, from: Data(#"{"id":"\#(id)","name":"Qonto"\#(extra)}"#.utf8))
}

let tafUnusedConnectionTests: [Test] = [
    Test("a Setup row carries tafs cloud's unused words whole; one missing its line, its button or its confirmation's title, or another shape, has none") {
        let old = try row("g_old", #","unused":\#(unused)"#)
        try expectEqual(old.unused?.words, "No version of Unpaid Qonto invoices uses this connection.")
        try expectEqual(old.unused?.remove, "Disconnect")
        try expectEqual(old.unused?.confirmTitle, "Disconnect Qonto from Unpaid Qonto invoices?")
        try expectEqual(old.unused?.confirmBody, "The taf keeps working: no version uses it.")
        try expect(try row("g_new").unused == nil, "none sent: the row reads as before")
        try expect(try row("g", #","unused":{"words":"No version uses it.","remove":"Disconnect"}"#).unused == nil, "no confirmation")
        try expect(try row("g", #","unused":{"words":" ","remove":"Disconnect","confirm":{"title":"t"}}"#).unused == nil, "an empty line")
        try expect(try row("g", #","unused":{"words":"w","remove":"","confirm":{"title":"t"}}"#).unused == nil, "no button words")
        try expect(try row("g", #","unused":"yes""#).unused == nil, "another shape")
        let noBody = try row("g", #","unused":{"words":"w","remove":"Disconnect","confirm":{"title":"t"}}"#)
        try expect(noBody.unused != nil && noBody.unused?.confirmBody == nil, "a confirmation with no body still asks")
    },
    Test("the check is a POST to the taf's connection with an empty body and this device's planque proof; it disconnects nothing", awaiting: {
        let transport = CannedTransport([(200, #"{"unused":true,"grant":"g_old"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        try await cloud.disconnectCheck(taf: "taf_1", grant: "g_old", proof: "proof-1")
        try expectEqual(transport.sent.count, 1)
        try expectEqual(transport.sent[0].method, "POST")
        try expectEqual(transport.sent[0].path, "/v1/tafs/taf_1/connections/g_old/disconnect-check")
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), "{}")
        try expectEqual(transport.sent[0].headers["Planque-Device-Signature"], "proof-1")
        try expectEqual(transport.sent[0].headers["Authorization"], "Bearer tok")
    }),
    Test("still unused: tafs cloud's check, then the disconnect, then the Setup read again; what the disconnect says is said", awaiting: {
        var steps: [String] = []
        let said = await UnusedDisconnect.run(check: { steps.append("check") },
                                              disconnect: { steps.append("disconnect"); return nil },
                                              reread: { steps.append("reread") }, why: { _ in "why" })
        try expectEqual(steps, ["check", "disconnect", "reread"])
        try expect(said == nil, "done: nothing to say")
        let refused = await UnusedDisconnect.run(check: {}, disconnect: { "Not disconnected: planque refused." }, reread: {}, why: { _ in "why" })
        try expectEqual(refused, "Not disconnected: planque refused.")
    }),
    Test("in use now (409 in_use): nothing is disconnected, tafs cloud's words say why, and the Setup is read again", awaiting: {
        let transport = CannedTransport([(409, #"{"code":"in_use","words":"A held call still names this connection."}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        var steps: [String] = []
        let said = await UnusedDisconnect.run(check: { try await cloud.disconnectCheck(taf: "taf_1", grant: "g_old", proof: nil) },
                                              disconnect: { steps.append("disconnect"); return nil },
                                              reread: { steps.append("reread") },
                                              why: { ($0 as? CloudRefusal)?.words ?? "?" })
        try expectEqual(steps, ["reread"])
        try expectEqual(said, "A held call still names this connection.")
        try expect(transport.sent.first?.headers["Planque-Device-Signature"] == nil, "no proof: none sent")
    }),
]
