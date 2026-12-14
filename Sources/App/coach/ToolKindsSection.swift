import SwiftUI

/// "What this taf may do", by kind (design/coach-tool-kinds.md §2), as the iPad's `ToolKindsSection`: reads, changes, can't
/// be undone, deletes and money, each with how it runs. A tool is ? guessed where KIFF's floor is below its class and
/// ✓ known only where KIFF says review covers it (`kind_known`); others are unmarked. A click on a mark says why
/// (`ToolKinds.why`): KIFF guessed it, or KIFF checked it for the app. A tool KIFF doesn't know whose app marks it
/// read-only is "not known": its click offers "It only reads", whose line shows before OK keeps the pick, as the iPhone's.
/// The pick is signed only with the Card's confirm, as KIFF's preview shows it (`CoachModel.kindsToSign`).
struct ToolKindsSection: View {
    @Environment(\.words) private var words
    let rows: [ToolKindRow]
    /// The app the Card is for, for "Checked by KIFF for {app}": planque's name for the connection, as the card's own line.
    let app: String
    /// The approval's picks, and how one is kept or taken back (`CoachModel.pickKinds`).
    var pick: ([String: ToolKind]) -> Void = { _ in }
    var picks: [String: ToolKind] = [:]
    /// Approved on the phone or the iPad, not here (a re-ask of Setup's reads): no "It only reads", and an unknown tool's
    /// line says where it's said (`ToolKinds.why`).
    var onPhone = false
    @State private var explained: String?
    /// The tool whose "It only reads" is being said: its line shows before the pick is kept.
    @State private var saying: String?

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: words.line("taf.app.what_it_may_do"))
                let unknown = ToolKinds.unknownCount(rows)
                if unknown > 0 {
                    Text(verbatim: "? " + words.count("may_do.kind.unknown_count", unknown)).font(.system(size: 12))
                        .foregroundColor(Theme.amberText).accessibilityIdentifier("kinds.unknown-count")
                }
                ForEach(ToolKinds.groups(rows), id: \.kind) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: words.line(group.kind.nameKey) + " · " + words.line(group.kind.ruleKey))
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        ForEach(group.rows, id: \.action) { row in
                            let why = ToolKinds.why(row, app: app, words, onPhone: onPhone)
                            Button { explained = explained == row.action ? nil : row.action } label: {
                                HStack {
                                    Text(verbatim: row.title).font(.system(size: 13)).foregroundColor(Theme.ink)
                                    Spacer()
                                    mark(row)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(why == nil)
                            if explained == row.action, let why {
                                Text(verbatim: why).font(.system(size: 12)).foregroundColor(Theme.soft)
                                    .fixedSize(horizontal: false, vertical: true)
                                if row.sureness == .unknown, !onPhone { sayReads(row) }
                            }
                        }
                    }
                }
            }
            .padding(.top, 6)
            .accessibilityIdentifier("approval.kinds")
        }
    }

    @ViewBuilder private func mark(_ row: ToolKindRow) -> some View {
        switch row.sureness {
        case .known: Text(verbatim: "✓ " + words.line("may_do.kind.known")).font(.system(size: 12)).foregroundColor(Theme.ok)
        case .guessed: Text(verbatim: "? " + words.line("may_do.kind.guessed")).font(.system(size: 12)).foregroundColor(Theme.amber)
        // No ✓: that's KIFF's "checked" mark, and here it's the person's word, not KIFF's.
        case .unknown where row.saidReads:
            Text(verbatim: words.line("may_do.kind.you_said_reads")).font(.system(size: 12)).foregroundColor(Theme.ink)
        case .unknown: Text(verbatim: "? " + words.line("may_do.kind.unknown")).font(.system(size: 12)).foregroundColor(Theme.amberText)
        case .unmarked: EmptyView()
        }
    }

    /// "It only reads", on a `read` floor: its line first, then OK keeps the pick; said, Cancel takes it back.
    @ViewBuilder private func sayReads(_ row: ToolKindRow) -> some View {
        if row.saidReads && !row.picked {
            // The Card's own signed read: nothing to say again, and only this approval's pick can be taken back.
            EmptyView()
        } else if row.saidReads {
            Button(words.line("common.cancel")) { var p = picks; p[row.action] = nil; pick(p) }
                .font(.system(size: 12, weight: .semibold)).accessibilityIdentifier("kinds.unsay.\(row.action)")
        } else if saying == row.action {
            Text(verbatim: words.line("may_do.kind.you_say_reads", ["tool": row.title])).font(.system(size: 12)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("kinds.you-say-reads")
            HStack(spacing: 16) {
                Button(words.line("common.ok")) { var p = picks; p[row.action] = .read; pick(p); saying = nil }
                    .accessibilityIdentifier("kinds.say-ok.\(row.action)")
                Button(words.line("common.cancel")) { saying = nil }
            }
            .font(.system(size: 12, weight: .semibold))
        } else if row.mayBeSaidToRead {
            Button(words.line("may_do.kind.say_reads")) { saying = row.action }
                .font(.system(size: 12, weight: .semibold)).accessibilityIdentifier("kinds.say-reads.\(row.action)")
        }
    }
}
