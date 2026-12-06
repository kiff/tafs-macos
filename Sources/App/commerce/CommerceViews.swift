import SwiftUI

/// Shopping with a taf, on the Mac (kiff/tafs `docs/commerce.md`, contract `commerce.v1`): the ten screens, drawn from what
/// tafs cloud and KIFF answer. Every server word is drawn as sent; the app writes only its shared `commerce.*` lines, money
/// from minor units in the person's locale, and a Card's window from its own `card.window.*` keys. Images come only from
/// KIFF's refs; until a thumbnail is fetched, its place is drawn empty, never a shop's address.

/// An amount as the person's language writes it, or nothing for a currency v1 doesn't list.
private func money(_ minor: Int, _ currency: String, _ words: Words) -> String {
    Commerce.Money(minor: minor, currency: currency).written(words) ?? ""
}

/// A product's thumbnail place: KIFF's ref is fetched by the app, never the shop's image.
struct CommerceThumb: View {
    let ref: String
    var size: CGFloat = 56

    var body: some View {
        RoundedRectangle(cornerRadius: 8).fill(Theme.panel)
            .overlay(Image(systemName: "photo").foregroundColor(Theme.dim))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: 1. Search with shop lines

/// The search's one line, then one line per shop with its honest state. A stopped shop's next steps are buttons.
struct CommerceShopLinesView: View {
    @Environment(\.words) private var words
    let search: Commerce.Search
    let lines: [Commerce.ShopLine]
    var onStep: (Commerce.NextStep) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: search.ack).font(.system(size: 13)).foregroundColor(Theme.soft)
            ForEach(Array(Commerce.ShopLine.latest(lines).enumerated()), id: \.offset) { _, line in
                HStack(spacing: 8) {
                    Circle().fill(Self.dot(line.state)).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(verbatim: line.shopDomain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                    Spacer(minLength: 8)
                    Text(verbatim: line.words).font(.system(size: 13)).foregroundColor(Theme.soft)
                        .multilineTextAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
                ForEach(Array(line.nextSteps.enumerated()), id: \.offset) { _, step in
                    Button(step.label) { onStep(step) }.buttonStyle(.bordered)
                }
            }
        }
    }

    /// A shop's state as a dot: found green, stopped or timed out red, none grey, the rest waiting.
    static func dot(_ state: String) -> Color {
        switch state {
        case "found": return Theme.ok
        case "stopped", "timed_out": return Theme.no
        case "none": return Theme.dim
        default: return Theme.amber
        }
    }
}

// MARK: 2 and 3. Results as cards, and a late, lower price

/// One product card: its number once shown, its thumbnail, title, price in its currency ("from" when options change it),
/// and the shop's own domain.
struct CommerceProductCard: View {
    @Environment(\.words) private var words
    let product: Commerce.Product
    var open: () -> Void = {}

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                CommerceThumb(ref: product.thumbRef)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: (product.rank.map { "#\(words.number($0)) " } ?? "") + product.title)
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(2)
                    HStack(spacing: 8) {
                        Text(verbatim: priceLine).font(.system(size: 14, weight: .bold)).foregroundColor(Theme.ink)
                        Text(verbatim: product.shop.domain).font(Theme.mono(12)).foregroundColor(Theme.soft)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
        }
        .buttonStyle(.plain)
    }

    private var priceLine: String {
        let price = money(product.priceMinor, product.currency, words)
        return product.priceFrom ? words("commerce.price_from", ["price": price]) : price
    }
}

/// The taf's one line, the cards (eight at most, the rest behind Show more), the read line, and the shops still answering.
/// Cards keep their numbers and order; a late find comes as its own card below.
struct CommerceResultsView: View {
    @Environment(\.words) private var words
    let reply: String
    let products: [Commerce.Product]
    let readLine: String
    let stillChecking: [String]
    var late: [Commerce.Late] = []
    var open: (Commerce.Product) -> Void = { _ in }
    @State private var all = false

    /// The most cards shown before Show more (docs/commerce.md).
    static let cap = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: reply).font(.system(size: 14)).foregroundColor(Theme.ink)
            ForEach(Array((all ? products : Array(products.prefix(Self.cap))).enumerated()), id: \.offset) { _, product in
                CommerceProductCard(product: product) { open(product) }
            }
            if !all, products.count > Self.cap {
                Button(words.line("commerce.show_more", ["count": words.number(products.count - Self.cap)])) { all = true }
                    .buttonStyle(.link)
            }
            Text(verbatim: readLine).font(.system(size: 12)).foregroundColor(Theme.dim)
            ForEach(Array(late.enumerated()), id: \.offset) { _, find in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: find.words).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.ok)
                    CommerceProductCard(product: find.product) { open(find.product) }
                }
            }
            if !stillChecking.isEmpty {
                Text(words.line("commerce.still_checking", ["shops": words.list(stillChecking)]))
                    .font(.system(size: 12)).foregroundColor(Theme.dim)
            }
        }
    }
}

// MARK: 4 and 5. Product detail, and its link

/// A product's detail: its photos' places, price ("was" only from the 30-day low), unit price when the feed gives one,
/// seller (or that the shop didn't state one), delivery and returns, then its link, which asks first.
struct CommerceProductDetail: View {
    @Environment(\.words) private var words
    let product: Commerce.Product
    var openLink: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Array((product.imageRefs.isEmpty ? [product.thumbRef] : product.imageRefs).enumerated()), id: \.offset) { _, ref in
                    CommerceThumb(ref: ref, size: 96)
                }
            }
            Text(verbatim: product.title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
            HStack(spacing: 8) {
                Text(verbatim: money(product.priceMinor, product.currency, words)).font(.system(size: 18, weight: .bold))
                if let was = product.prior30dMinor, was > product.priceMinor {
                    Text(words.line("commerce.price_was", ["price": money(was, product.currency, words)]))
                        .font(.system(size: 13)).foregroundColor(Theme.soft)
                }
            }
            if let unit = product.unitPrice {
                Text(words.line("commerce.unit_price", ["price": money(unit.minor, unit.currency, words), "quantity": words.number(unit.per.qty),
                                                   "unit": unit.per.unit == "item" ? words("commerce.unit.item") : unit.per.unit]))
                    .font(.system(size: 12)).foregroundColor(Theme.soft)
            }
            CommerceSellerLine(seller: product.seller)
            if let delivery = product.delivery {
                Text(verbatim: delivery.words).font(.system(size: 13)).foregroundColor(Theme.soft)
            }
            if let returns = product.returnsPolicy {
                Text(verbatim: returns).font(.system(size: 13)).foregroundColor(Theme.soft)
            }
            Button(action: openLink) {
                Text(verbatim: product.shop.domain).font(Theme.mono(13))
            }
            .buttonStyle(.link)
        }
    }
}

/// Who sells it, as the shop states it; when it doesn't, says so plainly, never blank and never a guess.
struct CommerceSellerLine: View {
    @Environment(\.words) private var words
    let seller: Commerce.Seller?

    var body: some View {
        if let seller {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: seller.legalName).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                Text(verbatim: seller.address + " · " + seller.contact).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
        } else {
            Text(words.line("commerce.seller_unstated")).font(.system(size: 13)).foregroundColor(Theme.soft)
        }
    }
}

// MARK: 6. Cart, while pricing

/// One cart for one shop: its lines, delivery, discounts and total. While the total is an estimate there's no hold and no
/// Approve; once the shop prices it, the most the card can hold shows too.
struct CommerceCartView: View {
    @Environment(\.words) private var words
    let cart: Commerce.Cart

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: cart.shopDomain).font(Theme.mono(13)).foregroundColor(Theme.soft)
            ForEach(Array(cart.lines.enumerated()), id: \.offset) { _, line in
                HStack {
                    Text(verbatim: line.title + " × " + words.number(line.qty)).font(.system(size: 13)).foregroundColor(Theme.ink)
                    Spacer()
                    Text(verbatim: money(line.unitMinor * line.qty, cart.currency, words)).font(.system(size: 13))
                }
            }
            if let delivery = cart.deliveryMinor {
                HStack { Spacer(); Text(verbatim: money(delivery, cart.currency, words)).font(.system(size: 13)).foregroundColor(Theme.soft) }
            }
            HStack {
                Spacer()
                Text(verbatim: money(cart.totalMinor, cart.currency, words)).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
            }
            Text(verbatim: cart.words).font(.system(size: 12)).foregroundColor(cart.totalIsEstimate ? Theme.amberText : Theme.soft)
            CommerceSellerLine(seller: cart.seller)
        }
    }
}

// MARK: 7. Approve

/// The approval: every line of KIFF's words as sent (`Commerce.ApprovalLines`). This Mac approves only with its security
/// key, and only where the checkout lets keys sign; otherwise it says to approve on the phone and offers no Approve. A key
/// it can't draw, or no delivery line, means no Approve either: it signs only words it showed. No approval is sent in M1.
struct CommerceApproveView: View {
    @Environment(\.words) private var words
    let lines: Commerce.ApprovalLines
    /// The words' own button labels and prompt, as sent.
    let labels: [String: String]
    /// Whether Approve is offered here (`Checkout.approve`): every line drawn, the Card's currency the checkout's, and this
    /// Mac able to sign.
    let offered: Bool
    var approve: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.lines.enumerated()), id: \.offset) { _, line in
                switch line {
                case .text(let key, let text):
                    Text(verbatim: text).font(.system(size: key == "title" ? 16 : key == "total" ? 20 : 13,
                                                      weight: key == "title" || key == "total" ? .bold : .regular))
                        .foregroundColor(key == "title" || key == "total" ? Theme.ink : Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                case .items(_, let items):
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text(verbatim: item.name + (item.quantity.map { " " + $0 } ?? "")).font(.system(size: 13)).foregroundColor(Theme.ink)
                            Spacer()
                            Text(verbatim: item.amount).font(.system(size: 13))
                        }
                    }
                }
            }
            if offered {
                Button(labels["prompt"] ?? words("approval.approve"), action: approve).keyboardShortcut(.defaultAction)
            } else {
                Text(words.line("commerce.approve_on_your_phone")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
            }
        }
    }
}

// MARK: 8 and 9. Order and receipt, and a refusal

/// What KIFF knows of a purchase: its words and timeline as sent, and the receipt's who-charged and where-to lines.
struct CommerceOrderView: View {
    @Environment(\.words) private var words
    let order: Commerce.Order

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: order.words).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
            Text(verbatim: money(order.totalMinor, order.currency, words)).font(.system(size: 16, weight: .bold))
            Text(verbatim: order.boughtFor).font(.system(size: 12)).foregroundColor(Theme.soft)
            ForEach(Array(order.timeline.enumerated()), id: \.offset) { _, moment in
                Text(verbatim: moment.words).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
            ForEach([order.chargedBy, order.statementName, order.returnsTo, order.disputesTo].compactMap { $0 }, id: \.self) { line in
                Text(verbatim: line).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
            if let refusal = order.refusal { CommerceRefusalView(refusal: refusal) }
        }
    }
}

/// A refusal is an answer: its words as sent, and each next step as a button with its own label. While the money's
/// outcome is unknown, nothing offers to buy again.
struct CommerceRefusalView: View {
    @Environment(\.words) private var words
    let refusal: Commerce.Refusal
    var onStep: (Commerce.NextStep) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: refusal.words).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if let window = refusal.cardWindow, let each = CardWindow.each(window, words), let limit = refusal.limitMinor, let currency = refusal.currency {
                Text(verbatim: money(limit, currency, words) + " " + each).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
            HStack {
                ForEach(Array(refusal.nextSteps.enumerated()), id: \.offset) { _, step in
                    Button(step.label) { onStep(step) }.buttonStyle(.bordered).disabled(!refusal.mayBuyAgain && step.kind == "approve_new_total")
                }
            }
        }
    }
}

// MARK: 10. Search from a photo

/// A photo with or without words: on this Mac from a file or the clipboard, scaled down before it's sent, used once and
/// never kept (the search's own note says so).
struct CommercePhotoSearchView: View {
    @Environment(\.words) private var words
    let search: Commerce.Search?
    var choose: () -> Void = {}
    var paste: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(words.line("commerce.photo_choose"), action: choose)
                Button(words.line("commerce.photo_paste"), action: paste)
            }
            if let note = search?.photoNote {
                Text(verbatim: note).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
        }
    }
}
