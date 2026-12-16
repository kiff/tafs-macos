import SwiftUI

/// What the person wrote while the taf worked, as tafs cloud keeps it (`steering`, kiff/tafs docs/chat.md "Writing while
/// the taf works"), as Windows' `TafSteer` and Android draw it: their own words, dimmed, each with where it stands. What
/// the run hasn't read yet says it reads it at its next step; what waits in this chat says it goes once the taf is done;
/// what a stopped run never read says tafs cloud's why, with Retry, which sends it as a new message.
struct SteeringLines: View {
    let steering: Thread.Page.Steering
    /// The taf's name in its own chat; nil in Coach's.
    let taf: String?
    let retry: (String) -> Void
    @Environment(\.words) private var words

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            ForEach(Array(steering.untaken.enumerated()), id: \.offset) { _, line in
                own(line.text, under: taf.map { words.line("chat.steer.taf_reads_next", ["taf": $0]) } ?? words.line("chat.steer.coach_reads_next"))
            }
            if let held = steering.held {
                own(held.text, under: words.line("chat.held"))
            }
            ForEach(Array(steering.notSent.enumerated()), id: \.offset) { _, line in
                VStack(alignment: .trailing, spacing: 4) {
                    own(line.text, under: line.why)
                    HStack(spacing: 8) {
                        Text(words.line("chat.not_sent_short")).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.no)
                        Button(words.line("common.try_again")) { retry(line.text) }.buttonStyle(.link)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityIdentifier("chat.steering")
    }

    private func own(_ text: String, under: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel.opacity(0.6)))
            Text(verbatim: under).font(.system(size: 12)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
