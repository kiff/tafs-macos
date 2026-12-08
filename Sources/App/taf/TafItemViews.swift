import SwiftUI

/// A taf's items on its Activity, newest first: one generic card each (`TafItemCard`), drawn from what tafs cloud served
/// and nothing else. Where tafs cloud keeps none (its switch off), nothing is drawn.
struct TafItemsPanel: View {
    @Environment(\.words) private var words
    let items: [TafItem]
    /// tafs cloud has more after these (20 a page): More reads the next page. Nil draws no More.
    var more: (() -> Void)? = nil

    var body: some View {
        ForEach(items) { TafItemCardView(card: TafItemCard($0)) }
        // Whenever tafs cloud names a next page, even under an empty one: a viewer's page can be cut to none.
        if let more {
            Button(words.line("common.more"), action: more).buttonStyle(.link).font(.system(size: 13))
        }
    }
}

/// One item as the generic card: its icon and kind, its title, its state with its tone, the line saying where it comes
/// from, then its headline, facts, preview, steps and links. Every word is tafs cloud's line, drawn through `served`
/// (stripped of any mark of its own, then marked in this language's direction); words the taf quoted from someone
/// else are drawn as a quotation.
struct TafItemCardView: View {
    @Environment(\.words) private var words
    @Environment(\.openURL) private var openURL
    let card: TafItemCard

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: Self.symbol(card.icon)).font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Self.color(card.tone)).accessibilityHidden(true)
                Text(verbatim: words.served(card.kindLabel.text)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                Spacer(minLength: 8)
                if let label = card.stateLabel {
                    Text(verbatim: words.served(label)).font(.system(size: 12, weight: .semibold)).foregroundColor(Self.color(card.tone))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Self.color(card.tone).opacity(0.14)))
                }
            }
            said(card.title, size: 16, weight: .semibold)
            if let note = card.note { said(note, size: 13, weight: .regular, color: Theme.soft) }
            if let headline = card.headline {
                HStack(alignment: .firstTextBaseline) {
                    said(headline.label, size: 13, weight: .regular, color: Theme.soft)
                    Spacer(minLength: 8)
                    value(headline.display, by: headline.by, size: 18, weight: .bold)
                }
            }
            ForEach(Array(card.facts.enumerated()), id: \.offset) { _, fact in
                HStack(alignment: .firstTextBaseline) {
                    said(fact.label, size: 13, weight: .regular, color: Theme.soft)
                    Spacer(minLength: 8)
                    value(fact.display, by: fact.by, size: 13, weight: .regular)
                }
            }
            if let preview = card.preview { previewView(preview) }
            if !card.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let line = card.stepsLine {
                        Text(verbatim: words.served(line)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                    }
                    ForEach(Array(card.steps.enumerated()), id: \.offset) { _, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Self.color(TafItem.drawnTone(step.state.tone))).frame(width: 7, height: 7).accessibilityHidden(true)
                            said(TafItem.Said(text: step.text, by: step.by), size: 13, weight: .regular)
                            Spacer(minLength: 8)
                            if let at = step.atDisplay { Text(verbatim: drawn(at)).font(.system(size: 12)).foregroundColor(Theme.dim) }
                        }
                    }
                }
            }
            ForEach(Array(card.links.enumerated()), id: \.offset) { _, link in
                // https only, to the host the item names: anything else draws as text, never opens.
                if let url = Self.opened(link) {
                    Button { openURL(url) } label: {
                        Label(words.served(link.text), systemImage: "arrow.up.forward.square").font(.system(size: 13))
                    }
                    .buttonStyle(.link).help(link.host)
                } else {
                    Text(verbatim: words.served(link.text)).font(.system(size: 13)).foregroundColor(Theme.soft)
                }
            }
            Text(verbatim: words.served(card.source)).font(.system(size: 12)).foregroundColor(Theme.dim)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .accessibilityElement(children: .combine)
    }

    /// A value's `display` exactly as served (`TafItemCard.display`), as a quotation when the taf quoted it (`by: them`).
    @ViewBuilder
    private func value(_ display: String, by: String?, size: CGFloat, weight: Font.Weight) -> some View {
        let text = Text(verbatim: drawn(display)).font(.system(size: size, weight: weight)).foregroundColor(Theme.ink)
        if by == "them" { quotation(true) { text.italic() } } else { text }
    }

    private func drawn(_ display: String) -> String { TafItemCard.display(display, rightToLeft: words.isRightToLeft) }

    /// Someone else's words, set apart by a bar; anything else as it is.
    @ViewBuilder
    private func quotation<Content: View>(_ quoted: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        if quoted {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(Theme.line).frame(width: 2).accessibilityHidden(true)
                content()
            }
        } else {
            content()
        }
    }

    /// A line as its words are: the taf's own plainly, someone else's (`them`) as a quotation, set apart by a bar.
    @ViewBuilder
    private func said(_ line: TafItem.Said, size: CGFloat, weight: Font.Weight, color: Color = Theme.ink) -> some View {
        let text = Text(verbatim: words.served(line.text)).font(.system(size: size, weight: weight)).foregroundColor(color)
        if line.quoted {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(Theme.line).frame(width: 2).accessibilityHidden(true)
                text.italic().fixedSize(horizontal: false, vertical: true)
            }
        } else {
            text.fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func previewView(_ preview: TafItem.Preview) -> some View {
        switch preview {
        case .text(let line):
            said(line, size: 13, weight: .regular, color: Theme.soft)
        case .table(let columns, let rows, let by):
            quotation(by == "them") { VStack(alignment: .leading, spacing: 4) {
                HStack { ForEach(Array(columns.enumerated()), id: \.offset) { _, c in
                    Text(verbatim: words.served(c)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
                } }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(verbatim: words.served(cell)).font(.system(size: 13)).foregroundColor(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    } }
                }
            } }
        case .picture(_, let alt):
            // The picture's bytes come through tafs cloud's preview route; until it's read here, its words stand for it.
            Label(words.served(alt), systemImage: "photo").font(.system(size: 13)).foregroundColor(Theme.soft)
        case .products(let picks, let how):
            // As frame 2 (design/product-cards-mockup) and the iPhone's: each pick's title plain bold, its price as the shop
            // gives it ("from …"), the shop, and the shop's earlier price only where it states one. No pick buys.
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(picks.enumerated()), id: \.offset) { _, pick in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: words.served(pick.title.text)).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Text(verbatim: pick.from ? words("commerce.price_from", ["price": pick.price]) : pick.price)
                                .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                            Text(verbatim: words.served(pick.shop)).font(.system(size: 13)).foregroundColor(Theme.soft)
                        }
                        if let was = pick.was {
                            Text(verbatim: words("commerce.price_was", ["price": was])).font(.system(size: 12)).foregroundColor(Theme.dim)
                        }
                    }
                    // Each pick its own rounded card, as frame 2 draws them (the picture comes once tafs cloud's thumbnails are
                    // read here).
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Panel with a line, as frame 2: the secondary lines keep their 4.5:1 on it, light and dark.
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
                    .accessibilityElement(children: .combine)
                }
                if let how { said(how, size: 12, weight: .regular, color: Theme.dim) }
            }
            .accessibilityIdentifier("item-products")
        case .unknown:
            EmptyView()
        }
    }

    /// The address a link opens, as Windows' `Opens` and the iPhone's `opened`: parsed once, https only, no user or
    /// password, no port, exactly the host the item names (any case), and that same parsed `URL` is what opens, never the
    /// raw string read again. Anything else is nil and draws as text.
    static func opened(_ link: TafItem.Link) -> URL? {
        guard let u = URLComponents(string: link.url), u.scheme?.lowercased() == "https", u.port == nil,
              u.user == nil, u.password == nil, let host = u.host, !host.isEmpty,
              host.caseInsensitiveCompare(link.host) == .orderedSame, let url = u.url else { return nil }
        return url
    }

    /// The contract's icons as SF Symbols; `item` for any other (the card's fallback).
    static func symbol(_ icon: String) -> String {
        switch icon {
        case "receipt": return "doc.text"
        case "cart": return "cart"
        case "plane": return "airplane"
        case "train": return "tram"
        case "car": return "car"
        case "bed": return "bed.double"
        case "calendar": return "calendar"
        case "clock": return "clock"
        case "document": return "doc"
        case "signature": return "signature"
        case "person": return "person"
        case "people": return "person.2"
        case "chat": return "bubble.left"
        case "mail": return "envelope"
        case "phone": return "phone"
        case "ticket": return "ticket"
        case "chart": return "chart.bar"
        case "image": return "photo"
        case "money": return "banknote"
        case "box": return "shippingbox"
        case "truck": return "box.truck"
        case "pin": return "mappin"
        case "star": return "star"
        case "bell": return "bell"
        case "check": return "checkmark.circle"
        case "flag": return "flag"
        case "tag": return "tag"
        case "link": return "link"
        case "folder": return "folder"
        default: return "square.stack"
        }
    }

    /// The contract's tones as the app's colours; `neutral` for any other.
    static func color(_ tone: String) -> Color {
        switch tone {
        case "done": return Theme.ok
        case "waiting_on_you": return Theme.amberText
        case "in_progress": return Theme.blue
        case "failed": return Theme.no
        default: return Theme.dim
        }
    }
}
