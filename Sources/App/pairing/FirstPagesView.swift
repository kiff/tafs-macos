import SwiftUI

/// The first pages after a sign-in, as every app shows them (`FirstScreens`, kiff/tafs contracts/flows/welcome.json):
/// "Hi, I'm a taf", then "Coach gets me ready", then straight to Coach's box. They take the place of the four cards, and
/// show only when tafs cloud says so, once per person on any device. Their words and order are the shared file's.
struct FirstPagesView: View {
    @Environment(\.words) private var words
    @Environment(\.layoutDirection) private var direction
    @State private var index = 0
    /// Skip on either page, or the last page's button: tafs cloud is told, and Coach opens.
    let done: () -> Void

    private static let pages = FirstScreens.pages.filter { $0.when == .signedIn }
    private var page: FirstScreens.Page { Self.pages[index] }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                if page.back != nil {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { index -= 1 } } label: {
                        Label(words.line("common.back"), systemImage: direction == .rightToLeft ? "chevron.right" : "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.soft)
                }
                Spacer()
                Button(words.line(page.leave.words ?? "onboarding.skip")) { done() }
                    .buttonStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.soft)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("first-pages.skip")
            }

            picture
                .frame(maxWidth: .infinity)
                .frame(maxHeight: .infinity)
                // A picture of what the page says, not a control: its words are in the title and the body.
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 12) {
                if let title = page.title {
                    Text(words.line(title))
                        .font(Theme.display(30))
                        .foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(page.body, id: \.self) { key in
                    Text(words.line(key))
                        .font(.system(size: 16))
                        .foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                ForEach(Self.pages.indices, id: \.self) { i in
                    Circle()
                        .fill(i == index ? Theme.amber : Theme.dim.opacity(0.4))
                        .frame(width: 8, height: 8)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)

            Button(words.line(page.go.words ?? "common.next")) { go() }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("first-pages.go")
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 24)
        // On a Mac window, a phone's width, centred, as the welcome reads.
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    /// The button: to the page it names, or out to Coach.
    private func go() {
        if case .page(let id) = page.go.to, let next = Self.pages.firstIndex(where: { $0.id == id }) {
            withAnimation(.easeInOut(duration: 0.2)) { index = next }
        } else {
            done()
        }
    }

    @ViewBuilder private var picture: some View {
        switch page.picture {
        case "chat": chat
        default: Mascot(size: 160).padding(32)
        }
    }

    /// The example conversation, as Coach's chat draws it: the person's words on the trailing side, Coach's under its name.
    private var chat: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(page.chat.enumerated()), id: \.offset) { _, line in
                if line.from == "coach" {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: words.line("coach.title"))
                        Text(words.line(line.words)).font(.system(size: 15)).foregroundColor(Theme.ink)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.raised))
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(words.line(line.words))
                        .font(.system(size: 15)).foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.amber))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: 420)
    }
}

extension Notification.Name {
    /// Asks the signed-in window to open Coach's box: the first pages' way out.
    static let tafsOpenCoach = Notification.Name("tafs.open-coach")
}
