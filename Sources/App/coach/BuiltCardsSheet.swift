import SwiftUI

/// tafs cloud's Cards built from what the owner agreed (`built_cards`), drawn after the card's Approve on a sheet of their own,
/// as the iPhone's `BuiltCardsSheet`: KIFF's own preview of exactly the request the security key signs, never Coach's draft,
/// KIFF's title and each Card's lines as KIFF wrote them (blank lines dropped, no direction character). Only this Approve goes
/// on to the security key, in its PIN sheet of its own; Cancel, or the sheet closed, sends nothing (`CoachModel.askBuiltCards`).
struct BuiltCardsSheet: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let preview: CoachModel.BuiltCardsPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: preview.cardTitle)
                ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, lines in
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
            .accessibilityIdentifier("built-cards.preview")
            HStack {
                Button(words.line("common.cancel")) { model.answerBuiltCards(false) }
                    .accessibilityIdentifier("built-cards.cancel")
                Spacer()
                // No key approves: a deliberate click, never the Return that clicked the card's Approve.
                Button(words.line("approval.approve")) { model.answerBuiltCards(true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("built-cards.approve")
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 460)
        // Closed any other way (Coach closed under it): nothing is signed, and the approval doesn't wait on it.
        .onDisappear { model.closeBuiltCards(preview.id) }
    }
}
