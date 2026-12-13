import SwiftUI

/// After an approval went back to the chat that asked: "2 more need you", once, as the iPad's `MoreNeedYouPill`, in the
/// mockup's amber with its text on it (design/approve-back-to-chat-mockup, frame 3), dark text in Dark Mode where the amber is
/// light. At the chat's top, as on the iPhone and iPad: the Mac's composer grows with dictation and files, so a pill just
/// above it could be covered. A click opens Needs you.
struct MoreNeedYouPill: View {
    @Environment(\.words) private var words
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Text(verbatim: words.lineCount("needs_you.more_need_you", count))
                .font(.system(size: 13, weight: .bold)).foregroundColor(Theme.onFill)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Theme.amberText))
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityIdentifier("chat.moreNeedYou")
    }
}
