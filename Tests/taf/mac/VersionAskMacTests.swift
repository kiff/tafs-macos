import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let notLive = #"{"versions":[{"n":3,"created":"2026-11-01T09:00:00Z","live":true},{"n":4,"created":"2026-11-20T09:00:00Z","live":false}],"switching":null}"#
private let live = #"{"versions":[{"n":3,"created":"2026-11-01T09:00:00Z","live":false},{"n":4,"created":"2026-11-20T09:00:00Z","live":true}],"switching":null}"#
private let waitsForCard = #"{"versions":[{"n":3,"created":"2026-11-01T09:00:00Z","live":true},{"n":4,"created":"2026-11-20T09:00:00Z","live":false}],"switching":{"n":4,"draft":"d1","at":"2026-11-24T01:00:00Z"}}"#
private let draft = #"{"id":"d1","agent_id":"a","status":"draft","version":"v7"}"#

/// A Mac with no security key, whose phone answers each ask as a test says: what was asked of it, in order, by its url's
/// path and body, and what tafs cloud was sent.
@MainActor
private final class AsksPhone {
    let cloud: CannedTransport
    let model: TafPagesModel
    var asked: [String] = []
    var answers: [AskStatus]
    var installed: [Int] = []

    init(cloud answers: [(Int, String)], kiff: [(Int, String)] = [], phone: [AskStatus]) {
        cloud = CannedTransport(answers)
        self.answers = phone
        model = TafPagesModel(cloud: CloudClient(transport: cloud, session: session), taf: "taf-1")
        model.account = AccountClient(transport: CannedTransport(kiff), session: session, sign: { _ in "t=x,v1=DEVICE" })
        model.versionAskCalls = { [unowned self] make in
            PhoneAsk.Calls(
                send: {
                    guard let ask = await make(), let wire = try? JSONSerialization.jsonObject(with: ask.body) as? [String: String] else { return .notAsked }
                    self.asked.append((URL(string: wire["url"] ?? "")?.path ?? "") + " " + (wire["body"] ?? ""))
                    return .asked(Asked(id: "ask_\(self.asked.count)", status: .open, expiresAt: "2099-01-01T00:00:00Z", phoneName: "Pixel"))
                },
                check: { [unowned self] a in
                    .now(Asked(id: a.id, status: self.answers.isEmpty ? .expired : self.answers.removeFirst(), expiresAt: "2099-01-01T00:00:00Z", phoneName: "Pixel"))
                },
                cancel: { a in .now(Asked(id: a.id, status: .cancelled, expiresAt: "2099-01-01T00:00:00Z", phoneName: "Pixel")) })
        }
        model.versionAskWait = { _ in }
        model.versionLookWait = {}
        model.installedVersion = { [unowned self] _, n in installed.append(n) }
    }

    var sent: [String] { cloud.sent.map { $0.method + " " + $0.path } }
}

/// One button that hands a card a computer can't sign to the phone, on a version: as
/// tafs-windows' `TafSwitch.AskAsync`, one by one.
let tafVersionAskMacTests: [Test] = [
    Test("a Mac with no key asks its phone, never says it can't approve; one with the key, or someone view-only, doesn't ask", awaiting: { @MainActor in
        let p = AsksPhone(cloud: [], phone: [])
        try expect(p.model.asksPhoneForVersions, "no key, a session that signs asks: Approve on my phone")
        p.model.viewOnly = true
        try expect(!p.model.asksPhoneForVersions, "view-only: nothing to approve")
        // A Mac added with a phone is view-only by KIFF's word for what it approves itself (`Me.viewOnly` takes `phone` in), and
        // asks that phone: as the shell sets both, it asks (v0.1-33's signed file said "This device can't approve" there).
        p.model.asksPhone = true
        try expect(p.model.asksPhoneForVersions, "a Mac added with a phone asks it, view-only or not")
        p.model.asksPhone = false
        p.model.viewOnly = false
        p.model.confirmWithKey = { _, _ in Data() }
        p.model.signWithKey = { _, _ in "" }
        try expect(!p.model.asksPhoneForVersions, "the key installs here itself")
    }),

    Test("a version with no Card: the switch is asked of the phone, the versions read until it's live, and the tafs read again", awaiting: { @MainActor in
        let p = AsksPhone(cloud: [(200, notLive), (200, notLive), (200, live)], phone: [.done])
        await p.model.askPhoneToInstall(4)
        try expectEqual(p.asked, [#"/v1/tafs/taf-1/versions/4/switch {"redraft":false,"stop_blocking":false}"#])
        // Nothing begun here: the switch is the phone's signed act, and this Mac only reads.
        try expectEqual(p.sent, ["GET /v1/tafs/taf-1/versions", "GET /v1/tafs/taf-1/versions", "GET /v1/tafs/taf-1/versions"])
        try expectEqual(p.installed, [4])
        try expect(p.model.versionError == nil, "live: nothing said")
    }),

    Test("a version that changes what the taf may do: after the switch's yes its Card, as KIFF keeps it, is asked as a second yes", awaiting: { @MainActor in
        let p = AsksPhone(cloud: [(200, notLive), (200, waitsForCard), (200, live)], kiff: [(200, draft)], phone: [.done, .done])
        await p.model.askPhoneToInstall(4)
        try expectEqual(p.asked.count, 2)
        try expect(p.asked[0].hasPrefix("/v1/tafs/taf-1/versions/4/switch "), "the switch first")
        try expect(p.asked[1].hasPrefix("/v1/me/agent-drafts/d1/confirm"), "then KIFF's confirm of that draft")
        try expect(p.asked[1].contains("v7"), "at the version this Mac read")
        try expectEqual(p.installed, [4])
    }),

    Test("one that already waits for its Card isn't asked for again: its Card is; and one live by now asks nothing", awaiting: { @MainActor in
        let waiting = AsksPhone(cloud: [(200, waitsForCard), (200, live)], kiff: [(200, draft)], phone: [.done])
        await waiting.model.askPhoneToInstall(4)
        try expectEqual(waiting.asked.count, 1)
        try expect(waiting.asked[0].hasPrefix("/v1/me/agent-drafts/d1/confirm"), "the Card alone")
        let already = AsksPhone(cloud: [(200, live)], phone: [])
        await already.model.askPhoneToInstall(4)
        try expect(already.asked.isEmpty, "live by now: nobody is asked")
        try expect(already.installed.isEmpty, "and nothing said installed")
    }),

    Test("no yes to the switch: nothing more is asked or read; no yes to the Card: the switch is dropped, so the taf runs as it was", awaiting: { @MainActor in
        let declined = AsksPhone(cloud: [(200, notLive)], phone: [.declined])
        await declined.model.askPhoneToInstall(4)
        try expectEqual(declined.asked.count, 1)
        try expectEqual(declined.sent, ["GET /v1/tafs/taf-1/versions"])
        try expect(declined.installed.isEmpty, "nothing installed")
        let noCard = AsksPhone(cloud: [(200, notLive), (200, waitsForCard), (200, #"{"cancelled":true}"#), (200, notLive)], kiff: [(200, draft)], phone: [.done, .declined])
        await noCard.model.askPhoneToInstall(4)
        try expectEqual(noCard.asked.count, 2)
        try expect(noCard.sent.contains("DELETE /v1/tafs/taf-1/switching"), "the switch dropped")
        try expect(noCard.installed.isEmpty, "nothing installed")
    }),

    Test("a yes after which the version is read nine times and is neither live nor waiting: it's said that it isn't live", awaiting: { @MainActor in
        let p = AsksPhone(cloud: [(200, notLive)] + Array(repeating: (200, notLive), count: VersionAsk.looks), phone: [.done])
        await p.model.askPhoneToInstall(4)
        try expectEqual(p.sent.count, 1 + VersionAsk.looks)
        try expectEqual(p.model.versionError, "Version 4 isn't live.")
        try expect(p.installed.isEmpty, "nothing said installed")
    }),
]
