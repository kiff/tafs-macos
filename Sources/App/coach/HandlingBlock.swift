import SwiftUI

/// How a row of the taf's running list is drawn on the full "What I'm handling" page (kiff/tafs docs/chat.md › What I'm
/// handling): its state as served, what names it in the account's own words, and since when. The chat itself shows the one line
/// tafs cloud serves (`HandlingLine`); the block it once drew above the chat is gone, since tafs cloud no longer serves it.
enum HandlingBlock {
    /// One row, as the full page draws it: its state as served, what names it, and since when.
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
