import Foundation

private let homeReadSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

let approvalsHomeReadMacTests: [Test] = [
    Test("Needs you says nothing waits only once Home is read: not yet before, its reason when it couldn't be read, and a later failed read keeps what was read", awaiting: { @MainActor in
        let model = NeedsYouModel(account: AccountClient(transport: CannedTransport([]), session: homeReadSession), route: .touchID)
        try expect(model.homeRead == .notYet, "before Home answers")
        model.homeUnread("offline")
        try expect(model.homeRead == .unread(why: "offline"), "Home couldn't be read: said, never none")
        let page = try AccountClient.decoder.decode(Home.Page.self, from: Data(#"{"tafs":[]}"#.utf8))
        model.show(page)
        try expect(model.homeRead == .read, "read")
        model.homeUnread("offline")
        try expect(model.homeRead == .read, "a read that fails after one that worked keeps what was read")
    }),
    Test("the page's empty state goes by Home's read, the shell tells Needs you each way Home's read ended, and an open list isn't swapped for the brief") {
        let page = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(page.contains("switch model.homeRead {\n                        case .read: nothing"), "nothing only once Home is read")
        try expect(page.contains(#"case .notYet: ProgressView().controlSize(.small).accessibilityIdentifier("needs_you.home_not_yet")"#), "not yet")
        try expect(page.contains(#"Text(words.line("common.could_not_read_why", ["what": words("needs_you.title"), "why": why]))"#), "couldn't be read, with why")
        let shell = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift", encoding: .utf8)
        try expect(shell.contains("case .loaded(let page): needsYou.show(page)\n        case .unread(let why): needsYou.homeUnread(why)"), "both ways Home's read ends reach Needs you")
        let brief = try String(contentsOfFile: "Sources/App/brief/BriefView.swift", encoding: .utf8)
        try expect(brief.contains(".onAppear { if model.brief == nil { showingList = true } }"), "opened before a brief: the list stays, the brief waits behind its button")
    },
]
