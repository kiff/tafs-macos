import SwiftUI

/// Coach's app event card (`app_event`, docs/coach.md), as the iPad's `AppEventCard`: once a version is live, each app
/// event it still waits on, drawn from the live dial's stop the card names (its label, words and filters, under the taf's
/// own name), never Coach's words. Approving it signs planque's trigger for the grant, a route this Mac never signs, so the
/// card says to approve it on another device, as the taf's Starts when does (`AppEventRow`); Not now answers it declined.
/// Once approved anywhere, the stop says it listens. A card whose version isn't the live dial's, or whose stop isn't on it,
/// says a newer dial replaced it.
struct AppEventCard: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let card: Thread.Card
    let event: Thread.Card.AppEvent
    let tafName: String
    let manages: Bool
    @State private var knob: Knob?
    @State private var failed: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let knob {
                if let stop = event.stop(on: knob) {
                    if !tafName.isEmpty {
                        Text(verbatim: tafName).font(.system(size: 15, weight: .bold)).foregroundColor(Theme.ink)
                    }
                    AppEventRow(item: stop, stop: nil, disabled: true, asksHere: manages)
                    if stop.approval?.state == "needed", card.answerState == nil, manages {
                        HStack {
                            Spacer()
                            Button(words.line("common.not_now")) { Task { await model.decline(card) } }
                                .buttonStyle(OutlineButtonStyle())
                                .disabled(model.answering != nil)
                                .accessibilityIdentifier("app_event.not_now")
                        }
                    }
                    if let why = model.notAnswered[card.key] {
                        Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(words.line("knob.replaced")).font(.system(size: 14)).foregroundColor(Theme.soft)
                }
            } else if let failed {
                Text(verbatim: failed).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .task(id: event) { await load() }
    }

    private func load() async {
        do {
            knob = try await model.knob(taf: event.taf)
            failed = nil
        } catch {
            failed = CoachModel.why(error)
        }
    }
}
