import SwiftUI

/// A taf's Card tab as the owner chose it, "Your hands, then its own" (design/card-tab-three-ways, B): the band first, what asks
/// its person and what's left of each limit, warm and in the largest type; then what goes ahead; then the foot, small. Every word
/// is KIFF's or the shared strings': a sentence KIFF didn't send is none, and a group with no heading of KIFF's takes the shared one.
struct CardBandView: View {
    @Environment(\.words) private var words
    let band: CardBand
    /// Wide enough for two columns: the band on the left, what goes ahead and the foot on the right.
    var wide = false
    @State private var allShown = false
    @State private var detailsOpen = false

    /// How many lines of what goes ahead show before the rest fold.
    static let goesAheadShown = 4

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 24) {
                bandPanel.frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 16) { goesAhead; foot; details }.frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 16) { bandPanel; goesAhead; foot; details }
        }
    }

    private typealias Group = AccountClient.Draft.MayDoLines.Group
    private typealias Line = AccountClient.Draft.MayDoLines.Line

    /// A group's lines on top; what KIFF folded is under Details (`details`).
    private func lines(_ g: Group) -> [Line] { band.topGroups.first { $0.0 == g }?.1 ?? [] }
    private func heading(_ g: Group) -> String {
        lines(g).compactMap(\.groupWords).first ?? words.line(AccountClient.Draft.MayDoLines.titleKey(g))
    }

    /// What asks: its person first, and what it hands to them; warm. Where nothing asks, KIFF's sentence, calm.
    private var asks: [Line] { lines(.asksFirst) + lines(.handsToYou) }

    @ViewBuilder private var bandPanel: some View {
        let warm = !asks.isEmpty || !band.limits.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            if warm {
                Text(heading(.asksFirst).uppercased()).font(.system(size: 12, weight: .bold)).kerning(0.6).foregroundColor(Theme.amberText)
                ForEach(Array(asks.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line.words).font(.system(size: 19, weight: .semibold)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(band.limits.enumerated()), id: \.offset) { _, limit in LimitMeter(limit: limit) }
                if let reads = band.onlyReads { Text(verbatim: reads).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            } else if let none = band.asksNone {
                Text(none.uppercased()).font(.system(size: 12, weight: .bold)).kerning(0.6).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                if let reads = band.onlyReads {
                    Text(verbatim: reads).font(.system(size: 19, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                Text(words.line("taf.halt_any_time_below")).font(.system(size: 13)).foregroundColor(Theme.soft)
            } else if let reads = band.onlyReads {
                Text(verbatim: reads).font(.system(size: 19, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(warm ? Theme.amber.opacity(0.10) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(warm ? Theme.amber.opacity(0.45) : Theme.line, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-band")
    }

    @ViewBuilder private var goesAhead: some View {
        let ahead = lines(.goesAhead)
        if !ahead.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(heading(.goesAhead).uppercased()).font(.system(size: 12, weight: .bold)).kerning(0.6).foregroundColor(Theme.soft)
                let shown = allShown ? ahead : Array(ahead.prefix(Self.goesAheadShown))
                ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "•").foregroundColor(Theme.soft)
                        Text(verbatim: line.words).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !allShown && ahead.count > Self.goesAheadShown {
                    Button(words.lineCount("card.more", ahead.count - Self.goesAheadShown, ["count": String(ahead.count - Self.goesAheadShown)]) + " ›") { allShown = true }
                        .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                        .accessibilityIdentifier("card-band-more")
                }
            }
        }
    }

    /// What KIFF folded (its own stop beside a limit of the person's, say), word for word under Details: never a line of its own
    /// beside what asks, and never left out.
    @ViewBuilder private var details: some View {
        let folded = band.foldedWords
        if !folded.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Button(words.line(detailsOpen ? "coach.details_open" : "coach.details_closed")) { detailsOpen.toggle() }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft)
                    .accessibilityIdentifier("card-band-details")
                if detailsOpen {
                    ForEach(Array(folded.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// What it can't, small, under a rule.
    @ViewBuilder private var foot: some View {
        let cant = lines(.cant)
        if !cant.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(cant.enumerated()), id: \.offset) { i, line in
                    (i == 0 ? Text(heading(.cant)).bold() + Text(verbatim: " ") : Text(verbatim: ""))
                        .font(.system(size: 13)).foregroundColor(Theme.soft)
                        + Text(verbatim: line.words).font(.system(size: 13)).foregroundColor(Theme.soft)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One limit: what's left of it in KIFF's words, a meter only beside them, and of what it is, the Card's own line.
struct LimitMeter: View {
    let limit: CardBand.Limit
    var body: some View {
        if limit.leftWords != nil || limit.ofWords != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let left = limit.leftWords {
                    Text(verbatim: left).font(.system(size: 22, weight: .bold)).foregroundColor(Theme.ok).fixedSize(horizontal: false, vertical: true)
                }
                if let share = limit.share {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.line)
                            // What's left, as the bar the drawing has: full where nothing's used.
                            Capsule().fill(Theme.ok).frame(width: g.size.width * CGFloat(share))
                        }
                    }
                    .frame(height: 8)
                    .accessibilityHidden(true)
                }
                if let of = limit.ofWords { Text(verbatim: of).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
        }
    }
}
