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
        try expect(view.contains("if refusable, !model.offersApproveOnce(call) { refuseButton(call) }"), "alone, last, where Approve isn't offered")
        try expectEqual(view.components(separatedBy: "refuseButton(call)").count - 1, 2)
        try expect(view.contains("let refusable = !call.purchaseUnreadable || call.purchaseBinding != nil"), "no Refuse for a purchase with nothing to sign")
    },
]
