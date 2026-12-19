import Foundation

/// tafs's purchase contract (`contracts/purchase.json`), read from the shared files at the pin.
private func contract() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/purchase.json"))
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure(description: "purchase.json isn't an object") }
    return object
}

private func section(_ name: String, _ key: String = "value") throws -> [String: Any] {
    guard let part = try contract()[name] as? [String: Any], let value = part[key] as? [String: Any] else {
        throw Failure(description: "purchase.json has no \(name).\(key)")
    }
    return value
}

/// A held call carrying the contract's purchase, as KIFF's held list serves it.
private func heldPurchase(_ purchase: Any) throws -> Data {
    let one: [String: Any] = ["id": "exc_7f3a", "subject": "agent_shop", "action": "buy", "created_at": "2026-11-28T09:14:00Z",
                              "accounting_version": 1, "purchase": purchase]
    return try JSONSerialization.data(withJSONObject: ["exceptions": [one]])
}

private struct Held: Decodable { let exceptions: [HeldCall] }

let approvalsPurchaseTests: [Test] = [
    Test("the contract's approval reads as a purchase: the shop, the total, the lines and charges, every word as sent") {
        let approval = try section("approval")
        let p = try AccountClient.decoder.decode(Purchase.self, from: JSONSerialization.data(withJSONObject: approval))
        try expectEqual(p.version, 1)
        try expect(Purchase.isDigest(p.digest), "the digest is 64 hex")
        try expect(p.words.title.hasPrefix("Buy from "), "the shop: \(p.words.title)")
        try expect(!p.words.total.isEmpty && p.words.totalNote != nil, "the total, and what it includes")
        try expect(!p.words.lines.isEmpty && p.words.lines.allSatisfy { !$0.name.isEmpty && !$0.amount.isEmpty }, "each line as parts")
        try expect(!p.words.charges.isEmpty, "the charges, so the open list adds up")
        try expect(p.words.grant != nil && p.words.priceRule != nil && p.words.buysNow != nil, "what the approval allows, beside it")
        try expect(p.words.nothingUntil != nil && p.words.prompt != nil, "and what's said before the answer")
    },
    Test("the answer to a purchase's hold is the contract's vector, byte for byte: kiff.answer.v1's lines, then the purchase line") {
        let answer = try section("answer")
        guard let vector = (try contract()["answer"] as? [String: Any])?["vector"] as? [String: Any],
              let purchase = answer["purchase"] as? [String: Any],
              let caseID = purchase["case_id"] as? String, let version = purchase["version"] as? Int, let digest = purchase["digest"] as? String
        else { throw Failure(description: "purchase.json's answer has no vector") }
        let approval = try section("approval")
        var withWords = approval
        withWords["case_id"] = caseID
        withWords["version"] = version
        withWords["digest"] = digest
        let p = try AccountClient.decoder.decode(Purchase.self, from: JSONSerialization.data(withJSONObject: withWords))
        let message = KIFFMessage.answer(tenant: vector["tenant"] as? String ?? "", callID: vector["exception_id"] as? String ?? "",
                                         answer: .approveOnce, nextStep: nil, accountingVersion: vector["hold_version"] as? Int ?? 0,
                                         signedAt: vector["signed_at"] as? String ?? "", purchase: p.binding)
        try expectEqual(message, vector["message"] as? String ?? "")
        try expect(message.hasSuffix("\npurchase:\(caseID):\(version):\(digest)"), "the purchase line comes last")
    },
    Test("a held purchase is drawn as one, and a refusal signs its purchase line too") {
        let approval = try section("approval")
        let calls = try AccountClient.decoder.decode(Held.self, from: try heldPurchase(approval)).exceptions
        let call = try calls.first ?? { throw Failure(description: "no call") }()
        try expect(call.purchase != nil && !call.purchaseUnreadable, "read as a purchase")
        var signed = ""
        let transport = CannedTransport([(200, "{}")])
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        let client = AccountClient(transport: transport, session: session, signMessage: { signed = $0; return "SIG" })
        try await client.refuse(call, at: ISO8601DateFormatter().date(from: "2026-11-28T09:15:09Z")!)
        try expect(signed.hasSuffix("\n" + (call.purchase?.signedLine ?? "?")), "the refusal binds the case too: \(signed)")
    },
    Test("a purchase whose case can't be signed as sent is never answered here; one whose words don't read is refused for its case, never approved") {
        let approval = try section("approval")
        func with(_ change: (inout [String: Any]) -> Void) throws -> HeldCall {
            var p = approval
            change(&p)
            return try AccountClient.decoder.decode(Held.self, from: try heldPurchase(p)).exceptions[0]
        }
        func words(_ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
            { p in var w = p["words"] as? [String: Any] ?? [:]; change(&w); p["words"] = w }
        }
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        let caseBroken: [(String, (inout [String: Any]) -> Void)] = [
            ("a colon in the id", { $0["case_id"] = "pc_1:2" }),
            ("a new line in the id", { $0["case_id"] = "pc_1\npurchase:x" }),
            ("an id past 128", { $0["case_id"] = String(repeating: "a", count: 129) }),
            ("a digest that isn't 64 hex", { $0["digest"] = "ABC" }),
            ("version 0", { $0["version"] = 0 }),
        ]
        for (why, change) in caseBroken {
            let call = try with(change)
            try expect(call.purchase == nil && call.purchaseUnreadable && call.purchaseBinding == nil, why)
            let transport = CannedTransport([(200, "{}")])
            let client = AccountClient(transport: transport, session: session, signMessage: { _ in "SIG" })
            do { try await client.refuse(call); throw Failure(description: "\(why): it was sent") } catch let error as KIFFError {
                try expectEqual(error, .refused(status: 0, code: "purchase_unreadable"))
            }
            try expect(transport.sent.isEmpty, "\(why): nothing sent")
        }
        let wordsBroken: [(String, (inout [String: Any]) -> Void)] = [
            ("no total", words { $0["total"] = " " }),
            ("a shop of only a zero-width space", words { $0["title"] = "\u{200B}" }),
            ("a total of only characters that draw nothing", words { $0["total"] = "\u{2060}\u{FEFF}" }),
            ("no prompt", words { $0["prompt"] = nil }),
            ("no delivery", words { $0["delivery"] = nil }),
            ("a line that doesn't read", words { $0["lines"] = [["name": "x"]] }),
        ]
        for (why, change) in wordsBroken {
            let call = try with(change)
            try expect(call.purchase == nil && call.purchaseUnreadable && call.purchaseBinding != nil, why)
            var signed = ""
            let transport = CannedTransport([(200, "{}")])
            let client = AccountClient(transport: transport, session: session, signMessage: { signed = $0; return "SIG" })
            try await client.refuse(call)
            try expect(signed.hasSuffix("\n" + (call.purchaseBinding?.signedLine ?? "?")), "\(why): refused for its case")
        }
        let long = try with { $0["case_id"] = String(repeating: "a", count: 128) }
        try expect(long.purchase != nil, "an id of 128 reads, as the other apps take it")
    },
    Test("who sells and buys, the Card it's under and the statement line are read as KIFF sends them; absent or blank, none") {
        var approval = try section("approval")
        var w = approval["words"] as? [String: Any] ?? [:]
        w["bought_for"] = "Sold by Test Pens, bought for you by tafs."
        w["card"] = "Under your Card \u{201C}Office supplies\u{201D}."
        w["statement"] = "The name on your statement isn't known yet."
        approval["words"] = w
        let p = try AccountClient.decoder.decode(Purchase.self, from: JSONSerialization.data(withJSONObject: approval))
        try expectEqual(p.words.boughtFor, "Sold by Test Pens, bought for you by tafs.")
        try expectEqual(p.words.card, "Under your Card \u{201C}Office supplies\u{201D}.")
        try expectEqual(p.words.statement, "The name on your statement isn't known yet.")
        // KIFF leaves `card` out when the Card has no name; a blank line is none, never an empty row.
        w.removeValue(forKey: "card"); w["statement"] = "  "
        approval["words"] = w
        let q = try AccountClient.decoder.decode(Purchase.self, from: JSONSerialization.data(withJSONObject: approval))
        try expectEqual(q.words.card, nil)
        try expectEqual(q.words.statement, nil)
        try expectEqual(q.words.boughtFor, "Sold by Test Pens, bought for you by tafs.")
    },
    Test("direction characters are taken out of a purchase's words") {
        var approval = try section("approval")
        var w = approval["words"] as? [String: Any] ?? [:]
        w["title"] = "Buy from \u{202E}nemuL eiretepaP"
        approval["words"] = w
        let p = try AccountClient.decoder.decode(Purchase.self, from: JSONSerialization.data(withJSONObject: approval))
        try expect(!p.words.title.unicodeScalars.contains { $0.value == 0x202E }, "no override left: \(p.words.title)")
    },
    Test("a call with no purchase is as before: no purchase line in what's signed") {
        let message = KIFFMessage.answer(tenant: "t1", callID: "exc_1", answer: .reject, nextStep: nil, accountingVersion: 3, signedAt: "2026-11-28T09:15:09Z")
        try expectEqual(message, "kiff.answer.v1\nt1\nexc_1\nreject\n\n\n3\n2026-11-28T09:15:09Z")
    },
]
