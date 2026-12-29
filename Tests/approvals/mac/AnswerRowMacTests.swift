import Foundation

/// A held call's answers on the Mac, as seen on v0.1-33's signed file: Refuse stood under every other answer, far from Approve. Where
/// Approve is offered here, Refuse stands beside it in one row; where it isn't, Refuse stands alone, last, as before.
let approvalsAnswerRowMacTests: [Test] = [
    Test("Refuse beside Approve in one row where Approve is offered, and alone, last, where it isn't: never twice, never none") {
        let view = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        guard let row = view.range(of: "if model.offersApproveOnce(call) {\n            // Approve and Refuse side by side") else {
            throw Failure(description: "the answer row")
        }
        let body = view[row.lowerBound...].prefix(400)
        try expect(body.contains("approveOnceButton(call)") && body.contains("if refusable { refuseButton(call) }"), "Approve, then Refuse, in the row")
        try expect(view.contains("if refusable, !model.offersApproveOnce(call), !askInRow(call) { refuseButton(call) }"), "alone, last, where Approve isn't offered")
        try expectEqual(view.components(separatedBy: "refuseButton(call)").count - 1, 3)
        try expect(view.contains("static func refusable(_ call: HeldCall) -> Bool { !call.purchaseUnreadable || call.purchaseBinding != nil }"),
                   "no Refuse for a purchase with nothing to sign")
    },
    // Seen on v0.1-34's signed file: on a Mac with no security key, Approve once is the button that asks the phone, and Refuse stood under it.
    Test("on a Mac with no key, Refuse stands beside the Approve once that asks the phone, and isn't drawn again last; once asked, the panel takes the button's place") {
        let view = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        guard let row = view.range(of: "            HStack(alignment: .top, spacing: 10) {\n                Button { Task { await model.askPhone(call) } } label: {") else {
            throw Failure(description: "the phone's ask row")
        }
        let body = view[row.lowerBound...].prefix(700)
        try expect(body.contains(#".accessibilityIdentifier("needs_you.ask_phone")"#) && body.contains("if Self.refusable(call) { refuseButton(call) }")
                   && body.contains(#".accessibilityIdentifier("needs_you.ask_row")"#), "Approve once, then Refuse, in one row")
        try expect(view.contains("guard model.route == .phoneOrPasskey, !call.partlyRead, !model.unnamed(call), model.offersAsk(call) else { return false }"),
                   "only where the card asks the phone")
        try expect(view.contains("guard let ask = model.phoneAsks[call.id] else { return true }\n        return ask.shown == .cancelled"),
                   "and no ask is under way: then the panel stands, and Refuse is last")
    },
]
