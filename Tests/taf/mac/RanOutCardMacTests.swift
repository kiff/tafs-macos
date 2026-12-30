import Foundation
import SwiftUI

/// A question that ran out, drawn in its taf's chat (design/a-question-that-ran-out-mockup): it draws with and without a sum, with
/// what wasn't done, and only the taf's page that has a client draws it.
private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

@MainActor
private func height(_ json: String) throws -> CGFloat {
    let item = try AccountClient.decoder.decode(RanOut.self, from: Data(json.utf8))
    let view = RanOutCard(item: item, cloud: CloudClient(transport: CannedTransport([]), session: session)) { _ in }
        .environment(\.words, Words.app).frame(width: 520)
    return NSHostingView(rootView: view).fittingSize.height
}

let tafRanOutMacTests: [Test] = [
    Test("a question that ran out draws in its chat, taller with the sum and the taf's words than without", awaiting: { @MainActor in
        let full = try height(#"{"id":"exc_1","taf":{"id":"taf-1","name":"Rae"},"title":"Refund a payment","amount":"€120.00","about":"Order 1042, the wrong size","asked":"2026-10-28T08:00:00Z","ran_out":"2026-10-29T08:00:00Z","nothing":"paid"}"#)
        let bare = try height(#"{"id":"exc_2","taf":{"id":"taf-1","name":"Rae"},"title":"Create an event","asked":"2026-10-28T08:00:00Z","ran_out":"2026-10-29T08:00:00Z","nothing":"done"}"#)
        try expect(bare > 60, "drawn: \(bare)")
        try expect(full > bare + 20, "the sum and what it was for are drawn: \(full) against \(bare)")
    }),
    Test("the card is the chat's, never Needs you's: the taf's page places it by when it ran out, and only with a client") {
        let page = try String(contentsOfFile: "Sources/App/taf/TafView.swift", encoding: .utf8)
        try expect(page.contains("for item in ranOut {") && page.contains("endRanOut(item.id)"), "each, until it's done again or left, then gone from the Overview's list")
        let overview = try String(contentsOfFile: "Sources/App/overview/OverviewView.swift", encoding: .utf8)
        try expect(overview.contains("page.ranOut.filter { $0.taf.id == id && !ranOutEnded.contains($0.id) }"), "ended once for every taf's chat, not per page")
        let card = try String(contentsOfFile: "Sources/App/taf/RanOutCard.swift", encoding: .utf8)
        try expect(card.contains(#"refusal.status == 409 && (refusal.error == "ran_out_over" || refusal.code == "ran_out_over")"#), "over for the whole account: it goes")
        try expect(page.contains("TafChatExtras.Extra(id: \"x|\" + item.id, at: item.ranOut,"), "at the time it ran out")
        try expect(page.contains("if let session { Task { await chat.open(chat: session) } }"), "Do it now opens the chat it started")
        let shell = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift", encoding: .utf8)
        try expect(shell.contains("ranOut: inSample ? [] : overview.ranOut(of: taf), ranOutUnread: !inSample && overview.ranOutUnread,"), "the sample draws none")
        try expect(shell.contains("endRanOut: { overview.endRanOut($0) },"), "ended in the Overview's model")
        let needs = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(!needs.contains("RanOutCard"), "Needs you draws none")
    },
    Test("a list of questions that ran out that tafs cloud couldn't read is said in the taf's chat, last, never as none") {
        try expectEqual(TafChatTimeline.placed(items: [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2)], extras: [.distantFuture]),
                        [.item(0), .item(1), .extra(0)])
        let page = try String(contentsOfFile: "Sources/App/taf/TafView.swift", encoding: .utf8)
        try expect(page.contains("        if ranOutUnread {"), "only when tafs cloud says so")
        try expect(page.contains(#"words.line("common.could_not_read_why", ["what": words("needs_you.ran_out.label"), "why": words("error.down")])"#))
        try expect(page.contains(#"TafChatExtras.Extra(id: "x|ran-out-unread", at: .distantFuture,"#), "after what the chat holds")
        let overview = try String(contentsOfFile: "Sources/App/overview/OverviewView.swift", encoding: .utf8)
        try expect(overview.contains("        return page.ranOutUnread"), "Home's own word for it")
        try expect(Words.app("common.could_not_read_why", ["what": Words.app("needs_you.ran_out.label"), "why": Words.app("error.down")])
            == "Not answered in time couldn't be read: It isn't working on our side right now. Try again later.")
    },
]
