import AppKit
import SwiftUI

// A mail-thread row as the Mac draws it (`CaseRowCard`): what the row can no longer show (tafs cloud's sentence for a knock
// gone, messages cut, a reply unsaved) is drawn under the subject, so the row grows by it.

@MainActor
private func rowHeight(_ row: DoorCaseRow) -> CGFloat {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
    let view = CaseRowCard(row: row, open: {}).frame(width: 420).environment(\.words, words)
    return NSHostingView(rootView: view).fittingSize.height
}

/// One of tafs cloud's case-row fixtures, read as the row, and the same row with its notes taken off.
private func rows(_ file: String) throws -> (noted: DoorCaseRow, bare: DoorCaseRow) {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(file)"))) as? [String: Any]
    guard var answer = root?["answer"] as? [String: Any] else { throw Failure(description: "\(file) has no answer") }
    let noted = try AccountClient.decoder.decode(DoorCaseRow.self, from: JSONSerialization.data(withJSONObject: answer))
    for key in ["knock_gone_line", "messages_cut_line", "unrecorded_line"] { answer[key] = nil }
    let bare = try AccountClient.decoder.decode(DoorCaseRow.self, from: JSONSerialization.data(withJSONObject: answer))
    return (noted, bare)
}

let caseRowMacTests: [Test] = [
    Test("a case row draws tafs cloud's sentence for what it can no longer show: with it, the row is taller than without", awaiting: { @MainActor in
        for file in ["door-case-knock-gone.json", "door-case-messages-cut.json", "door-case-unrecorded.json"] {
            let (noted, bare) = try rows(file)
            try expect(!noted.notes.isEmpty && bare.notes.isEmpty, "\(file): one note, then none")
            let with = rowHeight(noted), without = rowHeight(bare)
            try expect(with > without + 8, "\(file): the note is drawn (\(with) against \(without))")
        }
    }),
    Test("a thread's times: the hour alone today, the day and hour before, the year when it isn't this one, in the app's language") {
        let en = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let fr = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["fr"])
        let paris = TimeZone(identifier: "Europe/Paris")!
        let now = ISO8601DateFormatter().date(from: "2026-12-14T16:00:00Z")!
        func at(_ iso: String, _ words: Words, _ twentyFour: Bool = true) -> String? {
            CaseTime.line(iso, words: words, now: now, zone: paris, region: "FR", twentyFour: twentyFour)
        }
        try expectEqual(at("2026-12-14T08:12:00.000Z", en), "09:12")
        // Newer macOS joins the day period with a narrow no-break space (U+202F), macOS 12 with a plain one.
        try expectEqual(at("2026-12-14T08:12:00Z", en, false)?.replacingOccurrences(of: "\u{202F}", with: " "), "9:12 AM")
        let yesterday = at("2026-12-13T17:40:00.000Z", fr) ?? ""
        try expect(yesterday.contains("13") && yesterday.contains("déc") && yesterday.contains("18:40") && !yesterday.contains("2026"), yesterday)
        let lastYear = at("2025-12-13T17:40:00.000Z", en) ?? ""
        try expect(lastYear.contains("2025") && lastYear.contains("Dec"), lastYear)
        try expect(at("not a time", en) == nil, "a time that doesn't read draws none")
    },
    Test("the thread's note and draft lines: the short one in a narrow window, either when only one is served") {
        try expectEqual(CaseThreadView.pick(wide: "To Lucie Martin · not sent yet", short: "Not sent yet", narrow: true), "Not sent yet")
        try expectEqual(CaseThreadView.pick(wide: "To Lucie Martin · not sent yet", short: "Not sent yet", narrow: false), "To Lucie Martin · not sent yet")
        try expectEqual(CaseThreadView.pick(wide: "Wide", short: nil, narrow: true), "Wide")
        try expectEqual(CaseThreadView.pick(wide: " ", short: nil, narrow: false), nil)
    },
    Test("a thread with tafs cloud's lines draws them: the state, the since line, a reply's Sent by and the draft whole; Activity draws no button", awaiting: { @MainActor in
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let text = String(repeating: "I'm opening an inquiry with the carrier and will get back to you. ", count: 6)
        let body: [String: Any] = [
            "id": "c1", "door": "email", "from": "lucie@shop.example", "name": "Lucie Martin", "status": "waiting_on_you",
            "at": "2026-12-14T09:12:00.000Z", "source_line": "By email", "since_line": "Since 14 Dec",
            "state": ["code": "waiting_on_you", "label": "Needs you", "tone": "waiting_on_you"],
            "messages": [["dir": "out", "from": "s@us.example", "by": "owner", "by_line": "Sent by a person", "at": "2026-12-14T09:20:00.000Z", "text": "Hi"]],
            "proposal": ["kind": "draft", "draft": ["to": "lucie@shop.example", "subject": "Re: Order", "text": text, "text_sha256": "ab",
                                                   "line": "To Lucie Martin · by email · not sent yet", "short_line": "Not sent yet"]] as [String: Any],
            "actions": [["id": "send", "label": "Send", "signed": true, "prompt": "Send?"] as [String: Any], ["id": "edit", "label": "Edit"],
                        ["id": "reply_myself", "label": "Reply myself", "signed": true, "prompt": "Send?"] as [String: Any], ["id": "close", "label": "Close"]],
        ]
        let thread = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: body))
        var bare = body
        for key in ["source_line", "since_line", "state"] { bare[key] = nil }
        let old = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: bare))
        @MainActor func height(_ c: DoorCase, _ width: CGFloat) -> CGFloat {
            let view = CaseThreadView(view: c).frame(width: width).environment(\.words, words)
            return NSHostingView(rootView: view).fittingSize.height
        }
        // The draft is drawn whole: a narrow window is taller, never cut.
        try expect(height(thread, 380) > height(thread, 700) + 40, "the whole draft wraps in a narrow window")
        // The header's served lines are drawn: with them, the thread is taller.
        try expect(height(thread, 700) > height(old, 700) + 8, "the since line is drawn")
        // Activity is the record: whatever actions tafs cloud offers, the thread draws none, so it's no taller with them.
        var noActions = body
        noActions["actions"] = nil
        let actionless = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: noActions))
        try expect(!thread.drawnActions.isEmpty, "the case offers Send, Edit, Reply myself and Close")
        try expectEqual(height(thread, 700), height(actionless, 700))
    }),
]
