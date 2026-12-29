import AppKit
import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

/// Shows a view in an off-screen window for a moment, as the chat would, so its tasks run (as the batch screen tests do).
@MainActor
private func show<V: View>(_ view: V) async throws {
    let host = NSHostingView(rootView: view.frame(width: 420))
    host.frame = CGRect(x: 0, y: 0, width: 420, height: 400)
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 420, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.contentView = nil; window.close() }
    for _ in 0..<12 {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 50_000_000)
    }
}

let coachKnobCardMacTests: [Test] = [
    Test("a change's card for a taf this Mac's list doesn't hold yet reads the list once; one it holds reads nothing more", awaiting: { @MainActor in
        let transport = CannedTransport([(503, #"{"error":"down"}"#), (503, #"{"error":"down"}"#), (503, #"{"error":"down"}"#)])
        let unknown = TafPagesModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-new")
        var reads = 0
        unknown.refreshTafs = { reads += 1 }
        try await show(KnobDraftCard(tafName: "", version: 2, manages: false, pages: unknown))
        try expect(reads == 1, "the list read once for a taf it doesn't hold: \(reads)")
        let known = TafPagesModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
        var knownReads = 0
        known.refreshTafs = { knownReads += 1 }
        try await show(KnobDraftCard(tafName: "Weekly appointments", version: 2, manages: true, pages: known))
        try expect(knownReads == 0, "nothing more for one it holds: \(knownReads)")
    }),
    Test("a dial that couldn't be read keeps why, for the card to say with Try again, never a spinner with no end", awaiting: { @MainActor in
        let transport = CannedTransport([(503, #"{"error":"down"}"#)])
        let pages = TafPagesModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
        await pages.knob.load(words: Words.app)
        try expect(pages.knob.knob == nil, "nothing read")
        try expect(pages.knob.lastError?.isEmpty == false, "why it couldn't be read: \(pages.knob.lastError ?? "none")")
    }),
]
