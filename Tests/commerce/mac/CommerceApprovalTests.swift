import CryptoKit
import Foundation

private func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

private let approvalMacTests: [Test] = [
    Test("a shop that didn't state its seller: the product's seller row says so, never blank; the checkout's Approve keeps its other rules") {
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        try expectEqual(words("commerce.seller_unstated"), "The shop didn't state who sells this")
        let detail = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures/product-detail.json"))) as? [String: Any] ?? [:]
        let product = try Commerce.decoder.decode(Commerce.Product.self, from: try JSONSerialization.data(withJSONObject: detail["seller_unstated"] ?? [:]))
        try expectEqual(product.seller, nil)
        try expectEqual(product.returnsPolicy, nil)
        let approval = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures/approval.json"))) as? [String: Any] ?? [:]
        let data = try JSONSerialization.data(withJSONObject: approval["seller_unstated"] ?? [:])
        let checkout = try Commerce.decoder.decode(Commerce.Checkout.self, from: data)
        try expectEqual(checkout.seller, nil)
        let lines = Commerce.ApprovalLines(try Commerce.approvalWords(checkout: data), order: Commerce.approvalOrder)
        try expect(!lines.drawnKeys.contains("seller") && !lines.drawnKeys.contains("returns"), "no seller or returns line in KIFF's words")
        try expectEqual(checkout.approve(lines, securityKey: true).offered, true)
    },
    Test("screen 7: Approve needs the Card's currency, stated and the checkout's own; missing or another one, no Approve") {
        let file = URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures/approval.json")
        let page = try JSONSerialization.jsonObject(with: try Data(contentsOf: file)) as? [String: Any] ?? [:]
        func checkout(_ value: Any?) throws -> (Commerce.Checkout, Commerce.ApprovalLines) {
            guard let value else { throw Failure(description: "no checkout") }
            let data = try JSONSerialization.data(withJSONObject: value)
            let lines = Commerce.ApprovalLines(try Commerce.approvalWords(checkout: data), order: Commerce.approvalOrder)
            return (try Commerce.decoder.decode(Commerce.Checkout.self, from: data), lines)
        }
        let (same, lines) = try checkout(page["checkout"])
        try expectEqual(same.cardCurrency, same.currency)
        try expectEqual(same.approve(lines, securityKey: true).offered, true)
        try expectEqual(same.approve(lines, securityKey: false).why, "on_phone")
        // A shop in another currency than the Card (not served in v1, but never approved if it comes).
        let other = (page["other_currency"] as? [String: Any])?["checkout"]
        let (foreign, foreignLines) = try checkout(other)
        try expect(foreign.cardCurrency != nil && foreign.cardCurrency != foreign.currency, "the fixture's Card is in another currency")
        try expectEqual(foreign.approve(foreignLines, securityKey: true).why, "other_currency")
        // A checkout that doesn't say the Card's currency: fail closed.
        var missing = page["checkout"] as? [String: Any] ?? [:]
        missing.removeValue(forKey: "card_currency")
        let (unsaid, unsaidLines) = try checkout(missing)
        try expectEqual(unsaid.approve(unsaidLines, securityKey: true).why, "no_card_currency")
    },
    Test("screen 7: the approval's words hash, as drawn, to the checkout's words_sha256; a renamed copy never does") {
        let file = URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures/approval.json")
        let page = try JSONSerialization.jsonObject(with: try Data(contentsOf: file)) as? [String: Any] ?? [:]
        for name in ["checkout", "phone_only"] {
            guard let checkout = page[name] as? [String: Any], let approval = checkout["approval"] as? [String: Any],
                  let want = approval["words_sha256"] as? String else { throw Failure(description: "no \(name)") }
            let bytes = try JSONSerialization.data(withJSONObject: checkout)
            let words = try Commerce.approvalWords(checkout: bytes)
            try expectEqual(try Commerce.wordsDigest(words, sha256: sha256), want)
            // What a keyed snake_case decoder would hand on: the same words with their keys renamed. Never what's signed.
            if case .object(var renamed) = words, let note = renamed.removeValue(forKey: "total_note") {
                renamed["totalNote"] = note
                try expect(try Commerce.wordsDigest(.object(renamed), sha256: sha256) != want, "a renamed copy hashes differently")
            }
        }
    },
    Test("screen 7: every key of the approval's words is drawn but the button labels; an undrawn key or no delivery means no Approve") {
        let file = URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures/approval.json")
        let page = try JSONSerialization.jsonObject(with: try Data(contentsOf: file)) as? [String: Any] ?? [:]
        for name in ["checkout", "phone_only"] {
            guard let checkout = page[name] as? [String: Any], let approval = checkout["approval"] as? [String: Any],
                  let raw = approval["words"] as? [String: Any] else { throw Failure(description: "no \(name)") }
            let words = try Commerce.approvalWords(checkout: try JSONSerialization.data(withJSONObject: checkout))
            let drawn = Commerce.ApprovalLines(words, order: Commerce.approvalOrder)
            // Every key the device would sign is on screen, or is one of the screen's own labels.
            try expectEqual(Set(drawn.drawnKeys).union(Commerce.ApprovalLines.labels), Set(raw.keys).union(Commerce.ApprovalLines.labels))
            try expectEqual(drawn.drawnKeys.count, raw.keys.filter { !Commerce.ApprovalLines.labels.contains($0) }.count)
            try expectEqual(drawn.approvable, true)
        }
        // A key the screen can't draw: no Approve.
        let odd = JCS.Value.object(["title": .string("Pay"), "delivery": .string("Lyon"), "card_total": .object(["minor": .number("38940")])])
        try expectEqual(Commerce.ApprovalLines(odd, order: Commerce.approvalOrder).why, "undrawn:card_total")
        // Words without a delivery line: no Approve, as a held purchase's card.
        let noDelivery = JCS.Value.object(["title": .string("Pay"), "total": .string("€379.00")])
        let lines = Commerce.ApprovalLines(noDelivery, order: Commerce.approvalOrder)
        try expectEqual(lines.approvable, false)
        try expectEqual(lines.why, "no_delivery")
        // A key the contract doesn't list yet is still drawn, after the known ones.
        let newKey = JCS.Value.object(["title": .string("Pay"), "delivery": .string("Lyon"), "zz_new": .string("Something new")])
        let drawnNew = Commerce.ApprovalLines(newKey, order: Commerce.approvalOrder)
        try expectEqual(drawnNew.drawnKeys, ["title", "delivery", "zz_new"])
        try expectEqual(drawnNew.approvable, true)
    },
]

/// The part's Mac tests: the approval rules, then the screens.
let commerceMacTests: [Test] = approvalMacTests + commerceScreenMacTests
