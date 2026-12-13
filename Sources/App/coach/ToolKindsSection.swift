import SwiftUI

/// "What this taf may do", by kind (design/coach-tool-kinds.md §2), as the iPad's `ToolKindsSection`: reads, changes, can't
/// be undone, deletes and money, each with how it runs. A tool is ? guessed where KIFF's floor is below its class and
/// ✓ known only where KIFF says review covers it (`kind_known`); others are unmarked. A click on a mark says why
/// (`ToolKinds.why`): KIFF guessed it, or KIFF checked it for the app. Nothing
/// here changes the Card: a kind is changed only on the sheet that signs it.
struct ToolKindsSection: View {
    @Environment(\.words) private var words
    let rows: [ToolKindRow]
    /// The app the Card is for, for "Checked by KIFF for {app}": planque's name for the connection, as the card's own line.
    let app: String
    @State private var explained: String?

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: words.line("taf.app.what_it_may_do"))
                ForEach(ToolKinds.groups(rows), id: \.kind) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: words.line(group.kind.nameKey) + " · " + words.line(group.kind.ruleKey))
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        ForEach(group.rows, id: \.action) { row in
                            let why = ToolKinds.why(row, app: app, words)
                            Button { explained = explained == row.action ? nil : row.action } label: {
                                HStack {
                                    Text(verbatim: row.title).font(.system(size: 13)).foregroundColor(Theme.ink)
                                    Spacer()
                                    mark(row.sureness)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(why == nil)
                            if explained == row.action, let why {
                                Text(verbatim: why).font(.system(size: 12)).foregroundColor(Theme.soft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.top, 6)
            .accessibilityIdentifier("approval.kinds")
        }
    }

    @ViewBuilder private func mark(_ sureness: ToolKindRow.Sureness) -> some View {
        switch sureness {
        case .known: Text(verbatim: "✓ " + words.line("may_do.kind.known")).font(.system(size: 12)).foregroundColor(Theme.ok)
        case .guessed: Text(verbatim: "? " + words.line("may_do.kind.guessed")).font(.system(size: 12)).foregroundColor(Theme.amber)
        case .unmarked: EmptyView()
        }
    }
}
