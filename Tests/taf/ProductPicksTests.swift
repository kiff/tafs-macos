import Foundation

// A product search's picks (`type: "products"`, `contracts/items-products.json`), as the iPhone's and Android's: ranked by
// rank, then the late finds; the shop's price, the shop, and the earlier price only in the price's own currency; a pick the
// contract doesn't allow is left out, and no pick buys.

private func productsServed() throws -> [String: Any] {
    let f = try (JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/items-products.json"))) as? [String: Any])
        .unwrap("items-products.json reads as an object")
    return try (f["served"] as? [String: Any]).unwrap("its served item")
}

private func decoded(_ served: [String: Any]) throws -> TafItem {
    try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served))
}

private func picks(_ items: [[String: Any]]) throws -> [TafItem.Pick]? {
    var s = try productsServed()
    s["preview"] = ["type": "products", "by": "tafs", "items": items]
    if case .products(let picks, _) = try decoded(s).preview { return picks }
    return nil
}

private func pick(_ product: String, rank: Int? = nil, late: Bool? = nil, price: String = "€10", currency: String = "EUR",
                  was: (String, String)? = nil, shop: String = "shop.example") -> [String: Any] {
    var p: [String: Any] = ["product": product, "title": ["text": "T \(product)", "by": "them"],
                            "price": ["value": ["type": "money", "amount_minor": 1000, "currency": currency], "display": price],
                            "shop_domain": shop]
    if let rank { p["rank"] = rank }
    if let late { p["late"] = late }
    if let was { p["was"] = ["value": ["type": "money", "amount_minor": 1200, "currency": was.1], "display": was.0, "by": "them"] }
    return p
}

let productPicksTests: [Test] = [
    Test("the fixture's picks read as served: by rank, the shop's price and shop, the earlier price only where stated, and the how line") {
        guard case .products(let picks, let how) = try decoded(productsServed()).preview else { throw Failure(description: "a products preview") }
        try expectEqual(picks.map(\.rank), [1, 2, 3])
        try expectEqual(picks.map(\.price), ["€379", "€429", "€449.99"])
        try expectEqual(picks.map(\.from), [false, true, false])
        try expectEqual(picks.map(\.shop), ["tv-shop-a.example", "boutique-b.example", "tv-shop-a.example"])
        try expectEqual(picks.map(\.was), ["€399", nil, nil])
        try expectEqual(how?.text, "From the shops that answered, by price with delivery, delivery time and returns.")
    },
    Test("ranked by rank, then the late finds as served") {
        try expectEqual(try picks([pick("late1", late: true), pick("r2", rank: 2), pick("r1", rank: 1), pick("late2", late: true)])?.map(\.product),
                        ["r1", "r2", "late1", "late2"])
    },
    Test("a pick the contract doesn't allow is left out, and none left draws nothing") {
        var noTitle = pick("x", rank: 1); noTitle["title"] = ["text": "", "by": "them"]
        var noShop = pick("x", rank: 1); noShop.removeValue(forKey: "shop_domain")
        let bad: [[String: Any]] = [pick("", rank: 1), noTitle, pick("x", rank: 1, price: ""), pick("x", rank: 1, currency: ""),
                                    noShop, pick("x", rank: 0), pick("x", rank: 9), pick("x", rank: 1, late: true), pick("x")]
        for p in bad { try expect(try picks([p]) == nil, "\(p)") }
        try expectEqual(try picks(bad + [pick("ok", rank: 3)])?.map(\.product), ["ok"])
        var s = try productsServed()
        s["preview"] = ["type": "products", "by": "tafs", "items": [pick("x", rank: 99)]]
        try expectEqual(try decoded(s).preview, .unknown)
    },
    Test("the earlier price only in the price's own currency") {
        try expectEqual(try picks([pick("a", rank: 1, was: ("€12", "EUR"))])?.first?.was, "€12")
        try expectEqual(try picks([pick("a", rank: 1, was: ("$12", "USD"))])?.first?.was ?? nil, nil)
    },
    Test("the card draws each pick's title plain, the shared price words, and no buy button (source)") {
        let views = try String(contentsOf: URL(fileURLWithPath: "Sources/App/taf/TafItemViews.swift"), encoding: .utf8)
        let start = try views.range(of: "case .products(let picks, let how):").unwrap("the products branch")
        let end = try views.range(of: "case .unknown:", range: start.upperBound..<views.endIndex).unwrap("its end")
        let branch = String(views[start.lowerBound..<end.lowerBound])
        try expect(branch.contains(#"words("commerce.price_was", ["price": was])"#), "the shop's earlier price, in the shared words")
        try expect(branch.contains(#"words("commerce.price_from", ["price": pick.price])"#), "from …")
        try expect(!branch.contains("Button"), "no pick buys")
        try expect(!branch.contains("quotation("), "the title as frame 2 draws it: plain bold")
        try expect(branch.contains("RoundedRectangle(cornerRadius: 12).fill(Theme.panel)"), "each pick its own card, as frame 2: panel")
        try expect(branch.contains("RoundedRectangle(cornerRadius: 12).stroke(Theme.line)"), "with frame 2's border")
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: what) }
        return value
    }
}
