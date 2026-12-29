import SwiftUI

/// What a taf may do for this job, as KIFF serves it on the draft (`lines`, design/card-lines.md), as the iPhone's
/// `MayDoLinesView`: the four groups in order, each only when it has a line, each line in KIFF's words with its
/// category's name. Drawn by its frames (design/card-lines-apple-mockup). Every word is KIFF's or the shared words.
struct MayDoLinesView: View {
    @Environment(\.words) private var words
    let lines: AccountClient.Draft.MayDoLines
    @State private var detailsOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: words.line("may_do.heading")).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(lines.topGroups, id: \.0) { group, ls in
                groupView(group, ls)
            }
            // Details, on the same card and before the yes: every line KIFF folds, word for word (design/card-before-the-yes).
            if !lines.foldedWords.isEmpty {
                Button(words.line(detailsOpen ? "coach.details_open" : "coach.details_closed")) { detailsOpen.toggle() }
                    .buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.soft)
                    .padding(.top, 6)
                    .accessibilityIdentifier("may-do.details")
                if detailsOpen {
                    ForEach(Array(lines.foldedWords.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).font(.system(size: 12.5)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("may-do.details.lines")
                }
            }
            // Right above Approve: the approval is the agreement (a condition of tafs#3559's words review).
            Text(verbatim: words.line("may_do.one_approval")).font(.system(size: 12.5)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                .accessibilityIdentifier("may-do.one-approval")
        }
    }

    private func groupView(_ group: AccountClient.Draft.MayDoLines.Group, _ ls: [AccountClient.Draft.MayDoLines.Line]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(Self.color(group)).frame(width: 7, height: 7)
                // KIFF's heading in the card's language where it sends one, else the app's own (one card, one language).
                Text(verbatim: (lines.heading(group).words.map(words.drawn) ?? words.line(lines.heading(group).key)).uppercased())
                    .font(.system(size: 10.5, weight: .semibold)).foregroundColor(Self.color(group))
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            ForEach(Array(ls.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: line.words).font(.system(size: 13)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    let kind = lines.kindKey(line)
                    if let said = kind.words.map(words.drawn) ?? kind.key.map({ words.line($0) }) {
                        Text(verbatim: said).font(.system(size: 10.5)).foregroundColor(Theme.soft)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.raised))
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.panel))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("may-do.\(group.rawValue).\(line.category)")
            }
        }
    }

    static func color(_ g: AccountClient.Draft.MayDoLines.Group) -> Color {
        switch g {
        case .goesAhead: return Theme.ok
        case .asksFirst: return Theme.amberText
        case .handsToYou: return Theme.blue
        case .cant: return Theme.no
        }
    }
}
