import SwiftUI

/// After an approval went back to the chat that asked: "2 more need you", once, at the chat's top, as the iPad's
/// `MoreNeedYouPill` (design/approve-back-to-chat-mockup, frame 3). A click opens Needs you.
struct MoreNeedYouPill: View {
    @Environment(\.words) private var words
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text(verbatim: words.count("needs_you.more_need_you", count))
                .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Theme.panel))
                .overlay(Capsule().stroke(Theme.amber.opacity(0.5)))
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityIdentifier("chat.moreNeedYou")
    }
}
