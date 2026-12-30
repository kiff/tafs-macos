import Combine
import SwiftUI

/// A taf's Card tab, as the iPad's `card(_:)` (TafDetailView.swift:380-462): tafs cloud's words for
/// its time zone, the Cards as the wallet, what the front one lets the taf do, how KIFF counts it,
/// then, for whoever manages the taf, its halt, its versions, its usage and Revoke.
struct TafCardTab: View {
    @Environment(\.words) private var words
    let taf: Home.Taf
    /// Its Setup, halt and versions; nil where nothing reads them.
    let pages: TafPagesModel?
    let manages: Bool
    let issuedBy: String
    /// A new Coach conversation on this taf, for a Card whose tool isn't connected any more; nil offers none.
    var improveInCoach: (() -> Void)? = nil
    @Binding var front: String?
    var halted: () async -> Void = {}
    @State private var counting: TafCard?
    @State private var versionsOpen = false
    @State private var usageOpen = false
    @State private var confirmRevoke = false
    /// Why KIFF didn't revoke the Card, in the shared line.
    @State private var revokeFailed: String?
    @State private var width: CGFloat = 0
    /// KIFF's band as the tab last heard it from `pages`: the tab's own state, so the band's answer draws the tab again when it comes.
    /// Read through `pages` alone it never did (`pages` isn't observed here), and the Cards stood as before until the tab was left
    /// and opened again (seen on v0.1-34's signed file).
    @State private var band: TafPagesModel.State<CardBand> = .loading
    /// From this width the band and what goes ahead stand side by side, as the drawing's wide window.
    static let twoColumnsFrom: CGFloat = 820

    /// The band, where KIFF drew it whole for a taf with a Card: otherwise nil, and the tab is as it was.
    @MainActor private var drawnBand: CardBand? {
        guard case .loaded(let band) = band, band.cards > 0, band.unread == nil, !band.linesUnread, !band.lines.isEmpty else { return nil }
        return band
    }
    /// KIFF's sentence for lines it couldn't draw, shown above the Cards as they were.
    @MainActor private var bandUnreadWords: String? {
        guard case .loaded(let band) = band, band.unread != nil else { return nil }
        return band.unreadWords
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                timeZone
                cards
                managed
            }
            .padding(.bottom, Look.inset)
        }
        .background(GeometryReader { g in Color.clear.preference(key: CardTabWidth.self, value: g.size.width) })
        .onPreferenceChange(CardTabWidth.self) { width = $0 }
        .task(id: taf.cards.map(\.id)) { await pages?.loadBand(agent: taf.kiffAgent) }
        .onReceive(pages?.$band.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { band = $0 }
        .sheet(item: $counting) { card in CountedView(card: card) { counting = nil }.environment(\.words, words) }
        .sheet(isPresented: $versionsOpen) {
            if let pages { VersionsView(model: pages) { versionsOpen = false }.environment(\.words, words) }
        }
        .sheet(isPresented: $usageOpen) {
            if let pages { TafCreditsView(model: pages.credits, name: taf.name, manages: manages) { usageOpen = false }.environment(\.words, words) }
        }
    }

    /// tafs cloud's words for the zone its times are in, and in amber for a schedule kept in
    /// another zone, as sent.
    @ViewBuilder private var timeZone: some View {
        if let zone = taf.timeZoneWords { Text(verbatim: zone).font(.system(size: 13)).foregroundColor(Theme.soft) }
        if let zone = taf.scheduleTimeZoneWords { Text(verbatim: zone).font(.system(size: 13)).foregroundColor(Theme.amberText) }
    }

    /// No Card listed says nothing: tafs cloud sends no field that says one was revoked. The Cards
    /// as the iPad's wallet: a click brings one to the front, and what's under it is the front one's.
    @MainActor @ViewBuilder private var cards: some View {
        if let band = drawnBand {
            // The owner's drawing B: what asks and what's left, then what goes ahead, then the foot (design/card-tab-three-ways).
            CardBandView(band: band, wide: width >= Self.twoColumnsFrom)
        } else if let said = bandUnreadWords {
            // KIFF couldn't draw its lines just now, and says why: the Cards as before, under its sentence, never "nothing asks".
            Text(verbatim: said).font(.system(size: 13)).foregroundColor(Theme.amberText).fixedSize(horizontal: false, vertical: true)
        }
        if !taf.cards.isEmpty {
            if drawnBand == nil {
                CardStack(cards: taf.cards, color: Theme.tafColor(taf.color), issuedBy: issuedBy, front: $front)
                    .frame(maxWidth: .infinity)
            }
            if let shown = CardStack.front(of: taf.cards, front) {
                // A Card with no rules has no panel under it, never an empty one; under the band its lines are already said.
                if drawnBand == nil && !shown.rules.isEmpty { CardRulesPanel(card: shown) }
                // Its totals for each item apart ("1 call in any 7 days for each invoice id"), as tafs cloud says them.
                ForEach(shown.eachItem, id: \.self) { line in
                    Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }
                // How KIFF counts each of its tools, as the owner approved it: its own sheet.
                if !shown.counted.isEmpty {
                    PanelLink(action: { counting = shown }) {
                        Label(words.line("card.how_counted"), systemImage: "list.bullet.rectangle")
                            .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.amberText)
                    }
                    .accessibilityIdentifier("card-counted")
                }
                CardStateLines(card: shown, reconnect: manages ? improveInCoach : nil)
            }
        }
    }

    /// For whoever manages the taf: halting it, its versions, its usage, then Revoke.
    @MainActor @ViewBuilder private var managed: some View {
        let live = TafView.halts(manages: manages, state: taf.state)
        if let pages, live {
            // Halting is a job of its own: its row opens its screen.
            HaltRow(model: pages.halt, name: taf.name, halted: halted)
        }
        if let pages, manages {
            VersionsLink(model: pages) { versionsOpen = true }
            // Its credits this period, and its runs, as the iPad's Usage row.
            PanelLink(action: { usageOpen = true }) {
                Label(words.line("usage.label"), systemImage: "chart.bar")
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.amberText)
            }
        }
        if live {
            if pages?.viewOnly == true {
                // A view-only session isn't offered Revoke, on every device alike (the iPad's TafDetailView.swift:468-473).
                Text(words.line("taf.revoke_needs_approver")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let revoke = pages?.revokeCards {
                // A plain session call, as the iPad's: it only takes authority away, so no key is asked.
                Button(words.line("taf.revoke")) { confirmRevoke = true }
                    .buttonStyle(OutlineButtonStyle(color: Theme.no))
                    .alert(words.line("taf.revoke_title", ["taf": taf.name]), isPresented: $confirmRevoke) {
                        Button(words.line("taf.revoke_and_stop"), role: .destructive) {
                            Task {
                                do {
                                    try await revoke(taf.cards.map(\.id))
                                    revokeFailed = nil
                                } catch {
                                    revokeFailed = words.line("card.revoke_failed", ["why": NeedsYouModel.why(error)])
                                }
                            }
                        }
                        Button(words.line("common.cancel"), role: .cancel) {}
                    } message: { Text(words.line("taf.revoke_body")) }
                if let why = revokeFailed {
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The Card tab's way into the versions, as the iPad's (TafDetailView.swift:440-448): tafs cloud's
/// title for them ("Changes to how it runs") and its summary, from the Setup, read here too.
private struct VersionsLink: View {
    @Environment(\.words) private var words
    @ObservedObject var model: TafPagesModel
    let open: () -> Void

    var body: some View {
        PanelLink(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                Label(part?.title ?? words("version.changes_row"), systemImage: "square.stack.3d.up")
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.amberText)
                if let summary = part?.summary { Text(verbatim: summary).font(.system(size: 13)).foregroundColor(Theme.soft) }
            }
        }
        .task {
            // The iPad reads the Setup with the page; here, if its tab hasn't yet.
            if case .loading = model.setup { await model.loadSetup() }
        }
    }

    private var part: TafSetup.Part? {
        if case .loaded(let setup) = model.setup { return setup.versions }
        return nil
    }
}

/// A Setup or Card screen's way in, as the iPad's `PanelLink`: its label, and the caret that says
/// it opens, on a panel.
struct PanelLink<Content: View>: View {
    let action: () -> Void
    let label: () -> Content

    init(action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Content) {
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) {
            HStack {
                label()
                Spacer()
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A button for a change that is signed on the iPad, which this Mac can't sign yet: drawn as the
/// iPad's, in red, and a click shows the line for an approval made on another device
/// (`approval.device_can_not_approve_approve`). Nothing is sent.
struct ApprovalElsewhereButton: View {
    @Environment(\.words) private var words
    let title: String
    @State private var said = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(title) { said = true }
                .buttonStyle(OutlineButtonStyle(color: Theme.no))
            if said {
                // This Mac has no security key: what one is, then where to approve (tafs#1718).
                Text(words.line("approval.security_key.none_paired")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Each thing a Card lets the taf do, and what happens outside it, with its limits as the iPad's
/// `CardRule.summary`.
struct CardRulesPanel: View {
    @Environment(\.words) private var words
    let card: TafCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if card.kiffLines.isEmpty {
                ForEach(Array(card.rules.enumerated()), id: \.offset) { _, rule in row(rule) }
            } else {
                // KIFF's own lines for the Card as signed, as the approval screens draw them: whole, wrapped, never cut.
                ForEach(Array(card.kiffLines.enumerated()), id: \.offset) { _, group in
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(group.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: CallNames.visible(line)).font(.system(size: 13)).foregroundColor(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
    }

    private func row(_ rule: TafCard.Rule) -> some View {
        let summary = rule.summary(words)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: rule.label).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                if let outside = outsideWords(rule.outside) { Text(outside).font(.system(size: 12)).foregroundColor(Theme.soft) }
            }
            Spacer()
            // Its limits as the iPad's summary: held or refused above them.
            if !summary.isEmpty {
                Text(verbatim: summary).font(Theme.mono(12)).foregroundColor(Theme.ink).multilineTextAlignment(.trailing)
            }
        }
    }

    /// What happens outside a rule, in the shared words; nothing for a word tafs cloud may
    /// send that this app doesn't know.
    private func outsideWords(_ outside: TafCard.Rule.Outside) -> String? {
        switch outside {
        case .refuse: return words("card.outside_refused")
        case .hold: return words("card.outside_held")
        case .unknown: return nil
        }
    }
}

/// Card › How this is counted, as the iPad's `CountedView`: for each tool the Card covers, KIFF's
/// lines for how it's counted, under the tool's title. The app adds no words of its own.
struct CountedView: View {
    @Environment(\.words) private var words
    let card: TafCard
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(words.line("card.how_counted")).font(Theme.display(22)).foregroundColor(Theme.ink)
                Spacer()
                Button(words.line("common.done"), action: close).keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(card.counted, id: \.tool) { tool($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(width: 480, height: 440)
        .background(Theme.background)
        .accessibilityIdentifier("counted.\(card.title)")
    }

    private func tool(_ tool: TafCard.Counted) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: tool.title)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(tool.lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel))
        }
    }
}

/// Under a Card, as the iPad's (TafDetailView.swift:420-446): what's pending, in KIFF's words, for a live and active Card
/// only, since a test Card's totals aren't what the taf may do for real; and why its total has no currency, with Coach to
/// connect it again for whoever manages the taf.
struct CardStateLines: View {
    @Environment(\.words) private var words
    let card: TafCard
    let reconnect: (() -> Void)?

    var body: some View {
        if card.countsForReal {
            ForEach(card.pending, id: \.self) { line in
                Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let unit = card.unitWords {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: unit).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if let reconnect {
                    Button(words.line("connect.reconnect_in_coach"), action: reconnect)
                        .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
                }
            }
        }
    }
}

private struct CardTabWidth: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
