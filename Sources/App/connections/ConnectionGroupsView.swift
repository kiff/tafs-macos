import SwiftUI

/// Connections v2 on the Mac (the connections v2 design §3–§8): Account › Connect apps as tafs cloud groups and
/// words it, with the detail beside the list and Remove access as a dialog. Every line is tafs cloud's words, drawn as
/// sent; only the headings, the site count, and Remove access's progress and result are the app's words. Behind
/// `ConnectionGroups.enabled`.
struct ConnectionGroupsView: View {
    @Environment(\.words) private var words
    let groups: [ConnectionGroups.Group]
    @Binding var selected: String?
    /// Blocks whose sites are opened past the cut.
    @State private var opened: Set<String> = []

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if groups.contains(where: { if case .browser = $0 { return true } else { return false } }) {
                        heading(words("connect.v2.browsers"))
                    }
                    ForEach(groups) { group in
                        switch group {
                        case let .browser(_, _, _, _, title, blocks):
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                                ForEach(blocks) { block(.browser($0)) }
                            }
                        case let .apps(rows):
                            VStack(alignment: .leading, spacing: 8) {
                                heading(words("connect.v2.apps"))
                                ForEach(rows) { block(.app($0)) }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .frame(minWidth: 320, maxWidth: 420)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim).textCase(.uppercase)
    }

    private enum Item { case browser(ConnectionGroups.Block), app(ConnectionGroups.Row) }

    /// One block or row: read by VoiceOver as one element (browser, taf, number of sites, last used: design §8).
    @ViewBuilder private func block(_ item: Item) -> some View {
        let id: String = { switch item { case let .browser(b): return b.id; case let .app(r): return r.id } }()
        Button { selected = id } label: {
            VStack(alignment: .leading, spacing: 4) {
                switch item {
                case let .browser(b):
                    Text(verbatim: b.tafName).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                    sites(b)
                    Text(verbatim: b.identityWords).font(.system(size: 12)).foregroundColor(Theme.soft)
                    if let h = b.healthWords { Text(verbatim: h).font(.system(size: 12)).foregroundColor(Theme.amberText) }
                case let .app(r):
                    Text(verbatim: r.titleWords).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                    Text(verbatim: r.identityWords).font(.system(size: 12)).foregroundColor(Theme.soft)
                    if let u = r.usedByWords { Text(verbatim: u).font(.system(size: 12)).foregroundColor(Theme.dim) }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected == id ? Theme.chosen : Theme.panel))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// The sites as signed, lowercase, each isolated left to right (in Arabic too), cut after six in the server's order.
    @ViewBuilder private func sites(_ b: ConnectionGroups.Block) -> some View {
        let cut = ConnectionGroups.cut(b.sites, open: opened.contains(b.id))
        HStack(spacing: 6) {
            ForEach(cut.shown, id: \.self) { site in
                Text(verbatim: "\u{2066}" + site + "\u{2069}").font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.ink)
            }
            if cut.more > 0 {
                Button(words.count("connect.v2.more_sites", cut.more)) { opened.insert(b.id) }
                    .buttonStyle(.link).font(.system(size: 12))
            }
        }
    }

    /// The detail beside the list: the selected block's lines, or the column's empty state.
    @ViewBuilder private var detail: some View {
        if let id = selected, let item = find(id) {
            VStack(alignment: .leading, spacing: 10) {
                switch item {
                case let .browser(b):
                    Text(verbatim: b.tafName).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                    Text(verbatim: b.statusWords).font(.system(size: 13)).foregroundColor(Theme.soft)
                    ForEach(b.sites, id: \.self) { Text(verbatim: "\u{2066}" + $0 + "\u{2069}").font(.system(size: 13, design: .monospaced)) }
                    Text(verbatim: b.identityWords).font(.system(size: 12)).foregroundColor(Theme.soft)
                    if let u = b.usedByWords { Text(verbatim: u).font(.system(size: 12)).foregroundColor(Theme.dim) }
                case let .app(r):
                    Text(verbatim: r.titleWords).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                    Text(verbatim: r.statusWords).font(.system(size: 13)).foregroundColor(Theme.soft)
                    Text(verbatim: r.identityWords).font(.system(size: 12)).foregroundColor(Theme.soft)
                }
                Text(verbatim: words("connect.disconnect_button")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.no)
            }
            .padding(20)
        } else {
            Text(verbatim: words("connect.v2.pick")).font(.system(size: 13)).foregroundColor(Theme.dim).padding(20)
        }
    }

    private func find(_ id: String) -> Item? {
        for g in groups {
            switch g {
            case let .browser(_, _, _, _, _, blocks): if let b = blocks.first(where: { $0.id == id }) { return .browser(b) }
            case let .apps(rows): if let r = rows.first(where: { $0.id == id }) { return .app(r) }
            }
        }
        return nil
    }
}

/// Remove access's dialog body (design §6): the server's words first; then, as the call goes, "Removing access…", the
/// result for about two seconds, the server's words with Try again, or the single check after 20 seconds.
struct ConnectionRemovalView: View {
    @Environment(\.words) private var words
    let removeWords: String
    let state: ConnectionGroups.Removal
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: removeWords).font(.system(size: 13)).foregroundColor(Theme.ink)
            switch state {
            case .confirm:
                EmptyView()
            case .removing:
                HStack(spacing: 8) { ProgressView().scaleEffect(0.6); Text(verbatim: words("connect.disconnecting")) }
                    .accessibilityElement(children: .combine)
            case let .removed(leftovers):
                Text(verbatim: words("connect.v2.removed")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ok)
                if let l = leftovers { Text(verbatim: l).font(.system(size: 12)).foregroundColor(Theme.soft) }
            case let .refused(text):
                Text(verbatim: text).font(.system(size: 13)).foregroundColor(Theme.no)
                Button(words("common.try_again"), action: retry)
            case .checking:
                HStack(spacing: 8) { ProgressView().scaleEffect(0.6); Text(verbatim: words("connect.v2.checking")) }
                    .accessibilityElement(children: .combine)
            case .notConfirmed:
                Text(verbatim: words("connect.v2.not_confirmed")).font(.system(size: 13)).foregroundColor(Theme.amberText)
                Button(words("common.try_again"), action: retry)
            }
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
    }
}
