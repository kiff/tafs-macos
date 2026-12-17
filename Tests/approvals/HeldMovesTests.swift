import Foundation

/// A held money call's amount is KIFF's own (`moves`, cloud#736), as the iPhone's and Android's: KIFF's text when it read it
/// in a currency, "couldn't read" when it couldn't, and the numbers as before with no `moves` or one that doesn't read.
private func held(_ moves: String?) throws -> HeldCall {
    let extra = moves.map { #","moves":"# + $0 } ?? ""
    let json = #"{"id":"ce_7","subject":"refunds","action":"stripe.refund","title":"Refund a payment","created_at":"2026-12-16T18:00:00Z","accounting_version":1,"parameters":{"amount":999900},"parameter_units":{"amount":{"unit":"EUR","scale":2}}"# + extra + "}"
    return try AccountClient.decoder.decode(HeldCall.self, from: Data(json.utf8))
}

let approvalsHeldMovesTests: [Test] = [
    Test("a money call KIFF read carries KIFF's own text, never a figure worked out from its parameters") {
        let call = try held(#"{"read":true,"minor":2000,"currency":"EUR","scale":2,"text":"€20.00"}"#)
        try expect(call.moves == HeldCall.Moves(read: true, text: "€20.00"), "KIFF's text, not the €9,999.00 in its parameters")
        try expect(call.amount != nil, "the numbers stay read, and are drawn only when there's no moves")
    },
    Test("a money call KIFF couldn't read says so, with no figure") {
        try expect(try held(#"{"read":false}"#).moves == HeldCall.Moves(read: false, text: nil))
    },
    Test("moves sent in another shape is couldn't read, never a figure worked out here, and the hold still reads") {
        for bad in [#""€20""#, #"{"read":"true","minor":2000,"currency":"EUR","scale":2,"text":"€20.00"}"#,
                    #"{"read":true,"minor":2000,"currency":"eur","scale":2,"text":"€20.00"}"#,
                    #"{"read":true,"minor":-5,"currency":"EUR","scale":2,"text":"€20.00"}"#,
                    #"{"read":true,"minor":2000,"currency":"EUR","scale":2,"text":"  "}"#,
                    #"{"read":true,"minor":2000,"currency":"EUR","text":"€20.00"}"#] {
            let call = try held(bad)
            try expect(call.moves == HeldCall.Moves(read: false, text: nil), "fails closed: " + bad)
            try expect(call.id == "ce_7", "the hold reads")
        }
        try expect(try held(nil).moves == nil, "an older KIFF: as before")
        try expect(try held("null").moves == nil, "JSON null is no moves")
    },
    Test("KIFF's text loses direction characters before it's drawn") {
        try expect(try held(#"{"read":true,"minor":2000,"currency":"EUR","scale":2,"text":"\u202e€20.00"}"#).moves?.text == "€20.00")
    },
    Test("the card draws KIFF's amount first, then couldn't read, then the old figure; both words are shared lines") {
        let src = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        guard let kiff = src.range(of: "if let moves = call.moves, moves.read, let text = moves.text {"),
              let unread = src.range(of: "} else if call.moves?.read == false {"),
              let old = src.range(of: "} else if let amount = call.amount {") else { throw Failure(description: "the card's three branches") }
        try expect(kiff.lowerBound < unread.lowerBound && unread.lowerBound < old.lowerBound)
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(words("needs_you.moves", ["amount": "€20.00"]), "Amount: €20.00")
        try expectEqual(words("needs_you.moves_unread"), "KIFF couldn't read the amount.")
    },
]
