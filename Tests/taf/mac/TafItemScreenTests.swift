import AppKit
import SwiftUI

// Every item in tafs cloud's fixtures, drawn by the Mac's generic card (`TafItemCardView`), in English and in Arabic:
// each draws something, and the drawing doesn't depend on its kind (the same card twice draws the same pixels).

private func itemFixtures() throws -> [[String: Any]] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/items-fixtures.json"))
    let f = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    var out: [[String: Any]] = []
    for group in ["scenarios", "generated", "hostile", "served_only"] {
        for case let fixture as [String: Any] in (f[group] as? [Any]) ?? [] { if let s = fixture["served"] as? [String: Any] { out.append(s) } }
    }
    for case let viewer as [String: Any] in (f["right_to_left"] as? [Any]) ?? [] {
        for case let fixture as [String: Any] in (viewer["items"] as? [Any]) ?? [] { if let s = fixture["served"] as? [String: Any] { out.append(s) } }
    }
    return out
}

/// The generic card for an item, drawn 520 points wide at the height it needs, in `words`' language and direction.
@MainActor
private func cardBitmap(_ item: TafItem, _ words: Words) throws -> NSBitmapImageRep {
    let view = TafItemCardView(card: TafItemCard(item)).frame(width: 520).environment(\.words, words)
        .environment(\.layoutDirection, words.isRightToLeft ? .rightToLeft : .leftToRight)
    let size = CGSize(width: 520, height: ceil(NSHostingView(rootView: view).fittingSize.height))
    guard size.height > 40, let bitmap = Snapshot.bitmap(of: view, size: size) else {
        throw Failure(description: "\(words.language) \(item.id): nothing drawn")
    }
    return bitmap
}

@MainActor
private func cardPNG(_ item: TafItem, _ words: Words) throws -> Data {
    guard let png = Snapshot.png(try cardBitmap(item, words)) else { throw Failure(description: "\(item.id): no PNG") }
    return png
}

/// Whether `quoted` holds the quotation's bar where `plain` holds none: a column of one colour, other than the card's
/// panel, at least `tall` points high, where `plain` draws only the panel. A glyph's stem in a 13-point line is shorter,
/// and a value set apart only by its colour or slant draws no such column.
private func barDrawn(_ quoted: NSBitmapImageRep, besides plain: NSBitmapImageRep, tall: Int = 12) -> Bool {
    let width = Int(quoted.size.width), height = min(Int(quoted.size.height), Int(plain.size.height))
    guard let panel = Snapshot.hexes(plain, x: 8, y: height / 2).first else { return false }
    for x in 0..<width {
        var run = 0, colour: UInt32?
        for y in 0..<height {
            let q = Snapshot.hexes(quoted, x: x, y: y).first, p = Snapshot.hexes(plain, x: x, y: y).first
            if let q, q != panel, p == panel, colour == nil || colour == q {
                run += 1; colour = q
                if run >= tall { return true }
            } else {
                run = 0; colour = nil
            }
        }
    }
    return false
}

let tafItemMacTests: [Test] = [
    Test("a link opens only over https to the host the item names, and what opens is the URL that was checked") {
        func link(_ url: String, _ host: String) throws -> TafItem.Link {
            try AccountClient.decoder.decode(TafItem.Link.self, from: JSONSerialization.data(withJSONObject: ["text": "Open", "url": url, "host": host]))
        }
        try expectEqual(TafItemCardView.opened(try link("https://admin.shopify.com/orders/1", "admin.shopify.com"))?.absoluteString,
                        "https://admin.shopify.com/orders/1")
        // A backslash, read as a slash by one parser and not by another, never opens.
        try expectEqual(TafItemCardView.opened(try link(#"https://admin.shopify.com\@evil.example/"#, "admin.shopify.com")), nil)
        try expectEqual(TafItemCardView.opened(try link("https://admin.shopify.com@evil.example/", "admin.shopify.com")), nil)
        try expectEqual(TafItemCardView.opened(try link("http://admin.shopify.com/", "admin.shopify.com")), nil)
        try expectEqual(TafItemCardView.opened(try link("https://evil.example/", "admin.shopify.com")), nil)
        // As Windows' and the iPhone's: no user on the right host, no port, and the host in any case.
        try expectEqual(TafItemCardView.opened(try link("https://user@admin.shopify.com/", "admin.shopify.com")), nil)
        try expectEqual(TafItemCardView.opened(try link("https://admin.shopify.com:8443/", "admin.shopify.com")), nil)
        try expectEqual(TafItemCardView.opened(try link("https://Admin.Shopify.com/x", "admin.shopify.com"))?.host?.lowercased(), "admin.shopify.com")
        try expect(TafItemCardView.opened(try link("HTTPS://admin.shopify.com/x", "admin.shopify.com")) != nil, "an upper-case scheme opens")
    },
    Test("with more items at tafs cloud, the panel draws More after the cards; with none, it draws none", awaiting: { @MainActor in
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let item = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: try itemFixtures()[0]))
        let height: @MainActor ((() -> Void)?) -> CGFloat = { more in
            NSHostingView(rootView: VStack { TafItemsPanel(items: [item], more: more) }.frame(width: 520).environment(\.words, words)).fittingSize.height
        }
        try expect(height({}) > height(nil), "More is drawn only when there's a next page")
        // An empty page that still names a next keeps More.
        let empty: @MainActor ((() -> Void)?) -> CGFloat = { more in
            NSHostingView(rootView: VStack { TafItemsPanel(items: [], more: more) }.frame(width: 520).environment(\.words, words)).fittingSize.height
        }
        try expect(empty({}) > empty(nil), "More under an empty page")
    }),
    Test("a value the taf quoted (by them) is drawn as a quotation, set apart by its bar: the same fact in the taf's own words draws none", awaiting: { @MainActor in
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        for served in try itemFixtures() {
            guard let facts = served["facts"] as? [[String: Any]], facts.contains(where: { $0["by"] as? String == "them" }) else { continue }
            let quoted = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served))
            var own = served
            own["facts"] = facts.map { fact -> [String: Any] in var f = fact; f["by"] = "taf"; return f }
            let plain = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: own))
            try expect(try cardPNG(quoted, words) != cardPNG(plain, words), "\(quoted.id): a quoted fact is set apart")
            try expect(barDrawn(try cardBitmap(quoted, words), besides: try cardBitmap(plain, words)),
                       "\(quoted.id): a quoted fact is set apart by the quotation's bar")
            return
        }
        throw Failure(description: "no fixture quotes a fact")
    }),
    Test("every fixture item draws as the generic card, in English and in Arabic, and a renamed kind draws the same pixels", awaiting: { @MainActor in
        let strings = URL(fileURLWithPath: ".shared/app/strings")
        for language in ["en", "ar"] {
            let words = Words.load(folder: strings, preferred: [language])
            for served in try itemFixtures() {
                let item = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served))
                var renamed = served
                renamed["kind"] = "zz_renamed"
                let other = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: renamed))
                try expect(try cardPNG(item, words) == cardPNG(other, words), "\(language) \(item.id): a renamed kind draws the same")
            }
        }
    }),
]
