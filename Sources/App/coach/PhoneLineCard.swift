import SwiftUI

/// A proposed phone line (`phone_line`), tafs cloud's own card, as the iPad's `PhoneLineCard` and Android's
/// `PhoneLineCardView`: its title and line, and while it waits its button, which opens the taf's Setup › Starts when, where
/// the notice, Connect, its Card and "Get this number" are. Answered (claimed, or its offer lapsed), tafs cloud's words for
/// what came of it, and no button. Every word is tafs cloud's.
struct PhoneLineCard: View {
    let line: Thread.Card.PhoneLine
    let answered: String?
    /// Opens the taf's Setup; nil when this person can't open it there.
    let open: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: line.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
            Text(verbatim: line.line).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            if let answered {
                Text(verbatim: answered).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.dim)
            } else if let open, let label = line.open {
                Button(label, action: open).buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.amber.opacity(0.45), lineWidth: 1))
    }
}
