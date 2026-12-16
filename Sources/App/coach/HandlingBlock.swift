import SwiftUI

/// The taf's running list above its chat (kiff/tafs docs/chat.md › What I'm handling), drawn only when tafs cloud serves
/// it: a heading, each row's state as served and what names it in the account's own words, and how many more. A case's
/// row opens its record, read only; a run's row opens nothing here.
struct HandlingBlock: View {
    let handling: Handling
    /// Opens a case's record by its id; nil where nothing opens.
    var open: ((String) -> Void)? = nil
    @Environment(\.words) private var words

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(words.line("chat.handling.title")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(handling.rows) { row in
                if row.kind == .caseItem, let open {
                    Button { open(row.item) } label: { Line(row: row) }.buttonStyle(.plain)
                        .accessibilityIdentifier("handling.row")
                } else {
                    Line(row: row).accessibilityIdentifier("handling.row")
                }
            }
            if handling.more > 0 {
                Text(words.lineCount("chat.handling.more", handling.more)).font(.system(size: 12)).foregroundColor(Theme.dim)
                    .accessibilityIdentifier("handling.more")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.04)))
    }

    /// One row, as the chat's block and the full page both draw it: its state as served, what names it, and since when.
    struct Line: View {
        let row: Handling.Row
        @Environment(\.words) private var words

        var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: row.line).font(.system(size: 11, weight: .semibold)).foregroundColor(HandlingBlock.tone(row.state))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(HandlingBlock.tone(row.state).opacity(0.12)))
            if let name = HandlingBlock.name(row, words: words) {
                Text(verbatim: name).font(.system(size: 13)).foregroundColor(Theme.ink).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let since = row.since {
                Text(verbatim: AppDates.formatter(words, date: Calendar.current.isDateInToday(since) ? .none : .short, time: .short)
                        .string(from: since))
                    .font(.system(size: 11).monospacedDigit()).foregroundColor(Theme.dim)
            }
        }
        .contentShape(Rectangle())
        }
    }

    /// What names a row, only in the account's own words: a case's door, or a run's plain word. A schedule has no name
    /// that is words in every language, so `chat.handling.run_scheduled` waits for one.
    static func name(_ row: Handling.Row, words: Words) -> String? {
        switch row.kind {
        case .caseItem: return row.door.map { words.line("chat.handling.case_from", ["door": $0]) }
        case .run: return words.line("chat.handling.run")
        }
    }

    static func tone(_ state: Handling.State) -> Color {
        switch state {
        case .waitingOnYou: return Theme.no
        case .working: return Theme.ok
        case .waitingOnThem, .other: return Theme.dim
        }
    }
}
