import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
private let noCalls = #"{"exceptions":[]}"#

@MainActor
private func model(_ answers: [(Int, String)]) -> NeedsYouModel {
    let transport = CannedTransport(answers)
    let account = AccountClient(transport: transport, session: session, signMessage: { _ in "SIG" })
    return NeedsYouModel(account: account, route: .phoneOrPasskey, confirm: { _ in }, cloud: CloudClient(transport: transport, session: session),
                         proof: { nil })
}

private func page(_ json: String = repliesWaitingHome) throws -> Home.Page { try AccountClient.decoder.decode(Home.Page.self, from: Data(json.utf8)) }

let approvalsReplyWaitingMacTests: [Test] = [
    Test("Needs you lists the taf questions Home sends, and none once Home lists none (a sign-out's Home, another account's)", awaiting: { @MainActor in
        let model = model([(200, noCalls)])
        await model.load()
        model.show(try page())
        try expectEqual(model.repliesWaiting.map(\.run), ["run_1", "run_2"])
        // Home's count holds them already.
        try expectEqual(model.needsYouCount(), 2)
        // Without Home's count, they're counted here.
        let own = repliesWaitingHome.replacingOccurrences(of: #""needs_you":{"count":2,"words":"2 need you."},"#, with: "")
        model.show(try page(own))
        try expectEqual(model.needsYouCount(), 2)
        model.show(try page(#"{"tafs":[]}"#))
        try expectEqual(model.repliesWaiting, [])
    }),
    Test("Open on a question opens that question's taf on the chat its run waits in", awaiting: { @MainActor in
        let model = model([(200, noCalls)])
        await model.load()
        model.show(try page())
        var opened: [ReplyWaiting] = []
        let card = ReplyWaitingCard(waiting: model.repliesWaiting[1]) { opened.append($0) }
        card.open(card.waiting)
        try expectEqual(opened.map(\.taf), ["taf-aaaa0000000000000000"])
        try expectEqual(opened.map(\.session), ["sess_2"])
    }),
    Test("Open goes to the question's own taf, on its chat, at the chat its run waits in; a taf this Mac doesn't list opens nothing") {
        let page = try page()
        let target = ReplyWaitingOpen.target(page.repliesWaiting[1], in: page.tafs)
        try expectEqual(target?.taf.tafID, "taf-aaaa0000000000000000")
        try expectEqual(target?.tab, .chat)
        try expectEqual(target?.session, "sess_2")
        let elsewhere = ReplyWaiting(taf: "taf-bbbb0000000000000000", run: "run_9", session: "sess_9", words: .init(line: "l", open: "Open"))
        try expectEqual(ReplyWaitingOpen.target(elsewhere, in: page.tafs), nil)
        // Needs you's Open goes through it, and nowhere around it.
        let source = try String(contentsOf: URL(fileURLWithPath: "Sources/App/shell/SignedInView.swift"), encoding: .utf8)
        try expect(source.contains("ReplyWaitingOpen.target(waiting, in: overview.tafs)"), "Open uses the target")
        try expect(source.contains("open(target.taf, on: target.tab)") && source.contains("chat.open(chat: target.session)"), "the tab and the chat are the target's")
    },
    Test("the screenshots: Needs you with a taf's questions, light and dark", awaiting: { @MainActor in
        let model = model([(200, noCalls)])
        await model.load()
        model.show(try page())
        let folder = URL(fileURLWithPath: "build/screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for dark in [false, true] {
            let view = NeedsYouView(model: model, now: Date(timeIntervalSince1970: 1_794_679_800))
                .environment(\.words, Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]))
            guard let bitmap = Snapshot.bitmap(of: view, size: CGSize(width: 980, height: 700), dark: dark), let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG") }
            try png.write(to: folder.appendingPathComponent("needs-you-taf-question-en\(dark ? "-dark" : "").png"))
        }
    }),
]
