import SwiftUI

/// A question that ran out, in its taf's own chat for its week (design/a-question-that-ran-out-mockup, 29 December): what the
/// question showed, as the taf's, under "Nothing was paid." or "Nothing was done.", when it was asked and when it ran out, with
/// Do it now and Leave it. Never in Needs you and counted nowhere; nothing here answers or approves a call.
struct RanOutCard: View {
    @Environment(\.words) private var words
    let item: RanOut
    let cloud: CloudClient
    /// It's over here: left, or done again in a chat of its own, which `session` names.
    let ended: (_ session: String?) -> Void
    @State private var busy = false
    @State private var why: String?

    var body: some View {
        let clock = AppDates.formatter(words, date: .medium, time: .short)
        VStack(alignment: .leading, spacing: 8) {
            Text(words.line("needs_you.ran_out.label")).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
                .accessibilityIdentifier("ranout.label")
            Text(verbatim: item.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
            if let amount = item.amount {
                Text(verbatim: amount).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(Theme.soft)
            }
            if let about = item.about {
                Text(verbatim: about).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            Text(words.line(item.nothingKey)).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                .accessibilityIdentifier("ranout.nothing")
            Text(verbatim: words.line("needs_you.ran_out.asked", ["time": clock.string(from: item.asked)]) + " · "
                 + words.line("needs_you.ran_out.ran_out", ["time": clock.string(from: item.ranOut)]))
                .font(.system(size: 12)).foregroundColor(Theme.soft)
            if let why {
                Text(verbatim: words.drawn(why)).font(.system(size: 12)).foregroundColor(Theme.amberText).accessibilityIdentifier("ranout.why")
            }
            HStack(spacing: 10) {
                Button(words.line("needs_you.ran_out.do_it_now")) { act(again: true) }
                    .accessibilityIdentifier("ranout.again")
                Button(words.line("needs_you.ran_out.leave_it")) { act(again: false) }
                    .accessibilityIdentifier("ranout.leave")
            }
            .disabled(busy)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.soft.opacity(0.35)))
    }

    private func act(again: Bool) {
        busy = true
        why = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                if again {
                    ended(try await cloud.ranOutAgain(taf: item.taf.id, id: item.id).session)
                } else {
                    try await cloud.ranOutLeave(taf: item.taf.id, id: item.id)
                    ended(nil)
                }
            } catch let refusal as CloudRefusal where refusal.status == 409 && (refusal.error == "ran_out_over" || refusal.code == "ran_out_over") {
                // Over for the whole account (done or left on another device, or a week old): it goes, as on an answer.
                ended(nil)
            } catch {
                // Refused: tafs cloud's own words where it sent them, and the card stays.
                why = NeedsYouModel.why(error)
            }
        }
    }
}
