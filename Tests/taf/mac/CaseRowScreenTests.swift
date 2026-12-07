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
]
