import AppKit
import CryptoKit
import Foundation
import SwiftUI

/// The ten commerce screens drawn from the contract's fixtures, as the run's screenshots: English, French, Arabic (right to
/// left) and Japanese. Example data only.
private let fixtures = URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures")

private func page(_ name: String) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: try Data(contentsOf: fixtures.appendingPathComponent(name))) as? [String: Any] ?? [:]
}

private func decoded<T: Decodable>(_ type: T.Type, _ value: Any?) throws -> T {
    guard let value else { throw Failure(description: "nothing to decode as \(T.self)") }
    return try Commerce.decoder.decode(T.self, from: try JSONSerialization.data(withJSONObject: value))
}

@MainActor
private func shot<V: View>(_ view: V, _ name: String, _ language: String, height: CGFloat = 520) throws {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: [language])
    let drawn = view.padding(20).frame(width: 520, alignment: .topLeading).background(Theme.background)
        .environment(\.words, words)
        .environment(\.layoutDirection, words.isRightToLeft ? .rightToLeft : .leftToRight)
    guard let bitmap = Snapshot.bitmap(of: drawn, size: CGSize(width: 520, height: height)), let png = Snapshot.png(bitmap) else {
        throw Failure(description: "no PNG for \(name) in \(language)")
    }
    let folder = URL(fileURLWithPath: "build/screenshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try png.write(to: folder.appendingPathComponent("commerce-\(name)-\(language).png"))
}

let commerceScreenMacTests: [Test] = [
    Test("the screenshots: the ten commerce screens from the fixtures, in English, French, Arabic and Japanese", awaiting: { @MainActor in
        let shops = try page("search-shop-lines.json")
        let search = try decoded(Commerce.Search.self, shops["search"])
        let lines = try decoded([Commerce.Event].self, shops["events"]).compactMap(\.shopLine)
        let results = try page("results-cards.json")
        let products = try decoded([Commerce.Event].self, results["events"]).compactMap(\.product)
        let late = try decoded([Commerce.Event].self, try page("late-lower-price.json")["events"]).compactMap(\.late)
        let detail = try decoded(Commerce.Product.self, try page("product-detail.json")["product"])
        let unstated = try decoded(Commerce.Product.self, try page("product-detail.json")["seller_unstated"])
        let estimate = try decoded(Commerce.Cart.self, try page("cart-estimate.json")["cart"])
        let priced = try decoded(Commerce.Cart.self, try page("cart-priced.json")["cart"])
        let approval = try page("approval.json")
        let checkoutJSON = try JSONSerialization.data(withJSONObject: approval["checkout"] ?? [:])
        let checkout = try decoded(Commerce.Checkout.self, approval["checkout"])
        let words = try Commerce.approvalWords(checkout: checkoutJSON)
        let lines7 = Commerce.ApprovalLines(words, order: Commerce.approvalOrder)
        let digest7 = try Commerce.wordsDigest(words) { Data(SHA256.hash(data: $0)) }
        var labels: [String: String] = [:]
        for key in Commerce.ApprovalLines.labels { if let text = words[key]?.string { labels[key] = text } }
        let orders = try decoded([Commerce.Order].self, try page("orders.json")["orders"])
        let refusals = try decoded([Commerce.Refusal].self, try page("refusals.json")["refusals"])
        let photo = try decoded(Commerce.Search.self, try page("photo-search.json")["search"])
        for language in ["en", "fr", "ar", "ja"] {
            try shot(CommerceShopLinesView(search: search, lines: lines), "1-shop-lines", language)
            try shot(CommerceResultsView(reply: results["reply"] as? String ?? "", products: products,
                                         readLine: results["read_line"] as? String ?? "",
                                         stillChecking: results["still_checking"] as? [String] ?? []), "2-results", language)
            try shot(CommerceResultsView(reply: "", products: Array(products.prefix(1)), readLine: "", stillChecking: [], late: late),
                     "3-late", language)
            try shot(CommerceProductDetail(product: detail), "4-detail", language, height: 620)
            try shot(CommerceProductDetail(product: unstated), "4-detail-seller-unstated", language, height: 560)
            try shot(VStack(alignment: .leading, spacing: 16) { CommerceCartView(cart: estimate); CommerceCartView(cart: priced) },
                     "6-cart", language, height: 620)
            // This Mac with its security key, and without one (approve on the phone).
            try shot(CommerceApproveView(lines: lines7, labels: labels, offered: checkout.approve(lines7, wordsDigest: digest7, securityKey: true).offered),
                     "7-approve-key", language, height: 760)
            try shot(CommerceApproveView(lines: lines7, labels: labels, offered: checkout.approve(lines7, wordsDigest: digest7, securityKey: false).offered),
                     "7-approve-phone", language, height: 760)
            try shot(VStack(alignment: .leading, spacing: 16) { ForEach(Array(orders.prefix(4).enumerated()), id: \.offset) { CommerceOrderView(order: $0.element) } },
                     "8-orders", language, height: 760)
            try shot(VStack(alignment: .leading, spacing: 16) { ForEach(Array(refusals.prefix(4).enumerated()), id: \.offset) { CommerceRefusalView(refusal: $0.element) } },
                     "9-refusals", language, height: 620)
            try shot(CommercePhotoSearchView(search: photo), "10-photo", language, height: 200)
        }
    }),
]
