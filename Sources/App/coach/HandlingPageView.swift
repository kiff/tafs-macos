import SwiftUI

/// The running list's one line in the chat (kiff/tafs docs/chat.md › The full page): tafs cloud's line, written whole
/// ("Handling 11 · 2 need you"), as the iPhone's `HandlingLine`. A click opens the full page. Drawn only when tafs cloud
/// sends `handling_count` with a line.
struct HandlingLine: View {
    let line: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(verbatim: line).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.system(size: 11)).foregroundColor(Theme.dim).accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("handling.line")
    }
}

/// The full page, as the iPhone's `HandlingPageView`: tafs cloud's groups and their titles (Needs you first), each row as
/// the chat's block draws it, and the next page read as the person reaches the end. A page that can't be read says why,
/// with Try again, the first or a later one (`HandlingPaging`). A case's row opens its record; a run's opens nothing here.
struct HandlingPageView: View {
    @Environment(\.words) private var words
    let read: (String?) async throws -> HandlingPage
    /// Opens a case's record by its id, as the chat's block does.
    let openCase: (String) -> Void
    let close: () -> Void
    @State private var paging = HandlingPaging()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(words.line("chat.handling.title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(words.line("common.done"), action: close).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("handling.page.done")
            }
            .padding(16)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array((paging.page?.sections ?? []).enumerated()), id: \.offset) { _, section in
                        Eyebrow(text: section.title).padding(.top, 10)
                        ForEach(section.rows) { row(row: $0) }
                    }
                    footer
                }
                .padding(16)
            }
        }
        .frame(minWidth: 460, minHeight: 520)
        .background(Theme.background)
        .task { await more() }
    }

    @ViewBuilder private func row(row: Handling.Row) -> some View {
        if row.kind == .caseItem {
            Button { close(); openCase(row.item) } label: { HandlingBlock.Line(row: row) }.buttonStyle(.plain)
                .accessibilityIdentifier("handling.page.row")
        } else {
            HandlingBlock.Line(row: row).accessibilityIdentifier("handling.page.row")
        }
    }

    /// The end of what's shown: why the last read failed with Try again, the next page coming, or nothing.
    @ViewBuilder private var footer: some View {
        if let problem = paging.problem {
            Text(verbatim: problem).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Button(words.line("common.try_again")) { Task { await more() } }.buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("handling.page.try-again")
        } else if paging.page == nil || paging.page?.next != nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 8)
                .onAppear { Task { await more() } }
        }
    }

    @MainActor private func more() async {
        guard let cursor = paging.begin() else { return }
        do {
            paging.finish(.success(try await read(cursor)), why: NeedsYouModel.why)
        } catch {
            paging.finish(.failure(error), why: { Words.app("common.could_not_read_why", ["what": Words.app("chat.handling.title"), "why": NeedsYouModel.why($0)]) })
        }
    }
}
