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

/// One item as a card that leads with what it holds (design/typed-items-mockup, frame 2): its layout follows the fields
/// the item fills, never its kind, so any kind a taf makes gets it too. The icon, kind and state pill; the title and the
/// state's note; a headline, large; the preview at the card's full width; the steps folded into a bar with tafs cloud's
/// `steps_line` and the step under way; the facts tafs cloud marks for the card, in two columns; the source line last.
/// An item waiting on the person is outlined. A click opens the whole item (`whole`, frame 3): every fact, every step
/// with its time, its links and its source, as `read_item` gives the taf. Every word is tafs cloud's line, drawn through
/// `served`; words the taf quoted from someone else are drawn as a quotation. An item that fills only a title and a
/// state draws as before.
struct TafItemCardView: View {
    @Environment(\.words) private var words
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let card: TafItemCard
    /// The opened item (frame 3), in its own sheet, in place of the card.
    var whole = false
    @State private var opened = false

    var body: some View {
        if whole { wholeItem } else { cardView }
    }

    private var cardView: some View {
        Button { opened = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                header
                said(card.title, size: 16, weight: .semibold)
                if let note = card.note { said(note, size: 13, weight: .regular, color: Theme.soft) }
                if let headline = card.headline { headlineView(headline) }
                if let preview = card.preview { previewView(preview) }
                if !card.steps.isEmpty { stepsBar }
                if !card.cardFacts.isEmpty { factsView(card.cardFacts) }
                Text(verbatim: words.served(card.source)).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous)
                .fill(card.waiting ? Self.color(card.tone).opacity(0.06) : Color.clear).background(
                    RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel)))
            .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous)
                .stroke(card.waiting ? Self.color(card.tone) : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .sheet(isPresented: $opened) {
            ScrollView { TafItemCardView(card: card, whole: true) }
                .frame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 640)
                .background(Theme.background)
                .environment(\.words, words)
        }
    }

    private var wholeItem: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            said(card.title, size: 22, weight: .bold)
            if let note = card.note { said(note, size: 14, weight: .regular, color: Theme.soft) }
            if let preview = card.preview { previewView(preview) }
            if let headline = card.headline { headlineView(headline) }
            if !card.facts.isEmpty { factsView(card.facts) }
            if !card.steps.isEmpty { everyStep }
            ForEach(Array(card.links.enumerated()), id: \.offset) { _, link in
                // https only, to the host the item names: anything else draws as text, never opens.
                if let url = Self.opened(link) {
                    Button { openURL(url) } label: {
                        Label(words.served(link.text), systemImage: "arrow.up.forward.square").font(.system(size: 14))
                    }
                    .buttonStyle(.link).help(link.host)
                } else {
                    Text(verbatim: words.served(link.text)).font(.system(size: 14)).foregroundColor(Theme.soft)
                }
            }
            Text(verbatim: words.served(card.source)).font(.system(size: 12)).foregroundColor(Theme.dim)
            HStack {
                Spacer()
                Button(words.line("common.close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The item's icon on a tinted square, its kind, and its state pill in the state's tone.
    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: Self.symbol(card.icon)).font(.system(size: 14, weight: .semibold)).foregroundColor(Self.color(card.tone))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.raised))
                .accessibilityHidden(true)
            Text(verbatim: words.served(card.kindLabel.text)).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim)
            Spacer(minLength: 8)
            if let label = card.stateLabel {
                Text(verbatim: words.served(label)).font(.system(size: 12, weight: .semibold)).foregroundColor(Self.color(card.tone))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Self.color(card.tone).opacity(0.14)))
            }
        }
    }

    /// The headline: its label small, its `display` large under it, as served.
    private func headlineView(_ headline: TafItem.Value) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            said(headline.label, size: 13, weight: .regular, color: Theme.soft)
            value(headline.display, by: headline.by, size: 26, weight: .bold)
        }
    }

    /// Facts in two columns, each its label small over its `display`.
    private func factsView(_ facts: [TafItem.Value]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                  alignment: .leading, spacing: 10) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: 2) {
                    said(fact.label, size: 12, weight: .regular, color: Theme.soft)
                    value(fact.display, by: fact.by, size: 14, weight: .regular)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The steps folded: one segment a step in its state's tone, then `steps_line` and the step under way.
    private var stepsBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(card.steps.enumerated()), id: \.offset) { _, step in
                    Capsule().fill(Self.color(TafItem.drawnTone(step.state.tone))).frame(height: 4)
                }
            }
            .accessibilityHidden(true)
            if let line = card.barLine(served: words.served) {
                Text(verbatim: line).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
            }
        }
    }

    /// Every step with its time, as the opened item shows them.
    private var everyStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let line = card.stepsLine {
                Text(verbatim: words.served(line)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
            }
            ForEach(Array(card.steps.enumerated()), id: \.offset) { _, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Self.color(TafItem.drawnTone(step.state.tone))).frame(width: 7, height: 7).accessibilityHidden(true)
                    said(TafItem.Said(text: step.text, by: step.by), size: 14, weight: step.current == true ? .semibold : .regular)
                    Spacer(minLength: 8)
                    if let at = step.atDisplay { Text(verbatim: drawn(at)).font(.system(size: 12)).foregroundColor(Theme.dim) }
                }
            }
        }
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
