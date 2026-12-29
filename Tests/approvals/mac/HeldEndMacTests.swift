import Foundation

/// A held call leaves Needs you at its end, as on Windows: KIFF's list is read again just after the soonest end still ahead, and
/// what leaves is what KIFF stops listing, never what this Mac's clock says.
private func held(_ id: String, ends: String?) throws -> HeldCall {
    let end = ends.map { #","expires_at":""# + $0 + #"""# } ?? ""
    let json = #"{"id":""# + id + #"","subject":"desk-1","action":"send_reply","title":"Send a reply","created_at":"2026-12-29T16:00:00Z","accounting_version":3,"reason_text":"It waits for you.""# + end + "}"
    return try AccountClient.decoder.decode(HeldCall.self, from: Data(json.utf8))
}

let approvalsHeldEndMacTests: [Test] = [
    Test("KIFF's held calls are read again just after the soonest end still ahead; none past its end or with none is waited for") {
        let now = ISO8601DateFormatter().date(from: "2026-12-29T17:00:00Z")!
        let calls = [try held("a", ends: "2026-12-29T17:30:00Z"), try held("b", ends: "2026-12-29T17:10:00Z"),
                     try held("c", ends: "2026-12-29T16:50:00Z"), try held("d", ends: nil)]
        try expectEqual(NeedsYouModel.nextEnd(calls, now: now), ISO8601DateFormatter().date(from: "2026-12-29T17:10:02Z"))
        try expect(NeedsYouModel.nextEnd([try held("c", ends: "2026-12-29T16:50:00Z"), try held("d", ends: nil)], now: now) == nil,
                   "one past its end, as KIFF still lists it, has no end ahead: it stays until a read no longer lists it")
        let src = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(src.contains("            readAtNextEnd(read.calls)\n"), "each read schedules the next end")
        try expect(src.contains("endRead?.cancel()") && src.contains("guard !Task.isCancelled, let model = me.object else { return }"),
                   "one read waits at a time, and none once the page is gone")
    },
]
