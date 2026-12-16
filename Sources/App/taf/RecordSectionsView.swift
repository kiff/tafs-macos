import SwiftUI

/// Activity as the record (the support taf's frames, frame 5), as Android's `RecordSections` and the iPhone's: tafs cloud's
/// served sections, cases then senders the door doesn't know, each under its own title and grouped by the served day, 20 rows
/// a page, the next read as a section's end comes into view (one read at a time, each row once: `ActivitySection.join`). No
/// buttons: a row opens its case or its door, and a case waiting on the person carries the one link to where it's answered.
/// Every word is tafs cloud's; the app only lays them out. Where tafs cloud serves no sections yet, `fallback` draws the case
/// list as before.
struct RecordSectionsView<Fallback: View>: View {
    @Environment(\.words) private var words
    let load: (_ kind: String, _ cursor: String?) async throws -> ActivitySection?
    let key: String
    let open: (ActivitySection.Open) -> Void
    let openChat: () -> Void
    let fallback: () -> Fallback

    init(load: @escaping (_ kind: String, _ cursor: String?) async throws -> ActivitySection?, key: String,
         open: @escaping (ActivitySection.Open) -> Void, openChat: @escaping () -> Void,
         @ViewBuilder fallback: @escaping () -> Fallback) {
        self.load = load; self.key = key; self.open = open; self.openChat = openChat; self.fallback = fallback
    }

    @State private var pages: [String: [ActivitySection]] = [:]
    @State private var unserved = false
    @State private var error: String?
    @State private var reading: Set<String> = []
    @State private var failed: [String: String] = [:]
    @State private var readCursors: [String: Set<String>] = [:]

    var body: some View {
        Group {
            if unserved {
                fallback()
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if let error {
                        Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                        Button(words.line("common.try_again")) { Task { await first() } }
                            .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                    }
                    ForEach(ActivitySection.kinds, id: \.self) { kind in section(kind) }
                }
            }
        }
        .task(id: key) { await first() }
    }

    @ViewBuilder private func section(_ kind: String) -> some View {
        let shown = pages[kind] ?? []
        let entries = ActivitySection.join(shown)
        if !entries.isEmpty, let firstPage = shown.first {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: firstPage.title)
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                    if !entry.dayTitle.isEmpty, i == 0 || entries[i - 1].dayTitle != entry.dayTitle {
                        Text(verbatim: entry.dayTitle).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                    }
                    RecordRow(entry: entry, open: { if let o = entry.open { open(o) } }, openChat: openChat)
                }
                if let cursor = ActivitySection.nextCursor(shown, read: readCursors[kind] ?? []) {
                    if let why = failed[kind] {
                        Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no)
                        Button(words.line("common.try_again")) { more(kind, cursor) }
                            .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                            .accessibilityIdentifier("record.retry.\(kind)")
                    } else {
                        // Read as it comes into view: the record sits in Activity's lazy list.
                        Text(verbatim: words.line("common.loading")).font(.system(size: 13)).foregroundColor(Theme.dim)
                            .onAppear { more(kind, cursor) }
                            .accessibilityIdentifier("record.more.\(kind)")
                    }
                }
            }
            .accessibilityIdentifier("record.section.\(kind)")
        }
    }

    private func first() async {
        error = nil
        var read: [String: ActivitySection] = [:]
        do {
            for kind in ActivitySection.kinds {
                // Sections come together or not at all: one tafs cloud doesn't serve yet leaves the case list as before.
                guard let page = try await load(kind, nil) else { unserved = true; return }
                read[kind] = page
            }
        } catch {
            self.error = words.line("door.not_read")
            return
        }
        unserved = false
        pages = read.mapValues { [$0] }
        readCursors = [:]; failed = [:]; reading = []
    }

    private func more(_ kind: String, _ cursor: String) {
        guard !reading.contains(kind), !(readCursors[kind] ?? []).contains(cursor) else { return }
        reading.insert(kind)
        failed[kind] = nil
        Task {
            do {
                if let page = try await load(kind, cursor) {
                    readCursors[kind, default: []].insert(cursor)
                    pages[kind, default: []].append(page)
                }
            } catch {
                failed[kind] = words.line("door.not_read")
            }
            reading.remove(kind)
        }
    }
}

/// One row of the record: what happened, when, and where its answer is; a click opens its case or its door.
struct RecordRow: View {
    let entry: ActivitySection.Entry
    let open: () -> Void
    let openChat: () -> Void

    var body: some View {
        DoorPanel {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(verbatim: entry.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !entry.time.isEmpty { Text(verbatim: entry.time).font(.system(size: 12)).foregroundColor(Theme.dim) }
                    }
                    if let subject = entry.subject, subject != entry.title {
                        Text(verbatim: subject).font(.system(size: 13)).foregroundColor(Theme.soft).lineLimit(2)
                    }
                    // Its state as a chip, in tafs cloud's words (a row's `line`), then where it came from (`source_line`).
                    if let line = entry.line {
                        Text(verbatim: line).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.soft.opacity(0.12)).clipShape(Capsule())
                    }
                    if let source = entry.sourceLine { Text(verbatim: source).font(.system(size: 13)).foregroundColor(Theme.dim) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("record.row.\(entry.id)")
            if let link = entry.link {
                Button(action: openChat) {
                    Text(verbatim: link).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("record.link.\(entry.id)")
            }
        }
    }
}
