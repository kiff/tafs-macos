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
private func cardPNG(_ item: TafItem, _ words: Words) throws -> Data {
    let view = TafItemCardView(card: TafItemCard(item)).frame(width: 520).environment(\.words, words)
        .environment(\.layoutDirection, words.isRightToLeft ? .rightToLeft : .leftToRight)
    let size = CGSize(width: 520, height: ceil(NSHostingView(rootView: view).fittingSize.height))
    guard size.height > 40, let bitmap = Snapshot.bitmap(of: view, size: size), let png = Snapshot.png(bitmap) else {
        throw Failure(description: "\(words.language) \(item.id): nothing drawn")
    }
    return png
}

let tafItemMacTests: [Test] = [
    Test("a value the taf quoted (by them) is drawn as a quotation: the same fact in the taf's own words draws differently", awaiting: { @MainActor in
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        for served in try itemFixtures() {
            guard let facts = served["facts"] as? [[String: Any]], facts.contains(where: { $0["by"] as? String == "them" }) else { continue }
            let quoted = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served))
            var own = served
            own["facts"] = facts.map { fact -> [String: Any] in var f = fact; f["by"] = "taf"; return f }
            let plain = try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: own))
            try expect(try cardPNG(quoted, words) != cardPNG(plain, words), "\(quoted.id): a quoted fact is set apart")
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
