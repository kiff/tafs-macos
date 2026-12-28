import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let strings = URL(fileURLWithPath: ".shared/app/strings")
private let versions = #"{"versions":[{"n":3,"created":"2026-11-01T09:00:00Z","live":true},{"n":4,"created":"2026-11-20T09:00:00Z","live":false,"note":"Refunds up to €100"}],"switching":null}"#
private let card = #"""
{"id":"d1","agent_id":"a","status":"draft","version":"v7",
 "cards":[{"lines":["Refund a payment: up to €100.00 each"],"current":{"lines":["Refund a payment: up to €50.00 each"]}},
          {"lines":["Send an email"]}],
 "retires":[{"id":"c9","current":{"lines":["Delete files"]}}],
 "category_lines":[{"group":"goes_ahead","category":"payments","words":"Refund a payment: up to €100.00 each"},{"group":"asks_first","category":"mail","words":"Send an email: as before"},{"group":"cant","category":"files","words":"No longer: delete files"}]}
"""#
/// The same version as KIFF's words left out: its Cards' own lines alone.
private let bare = card.replacingOccurrences(of: #",\#n "category_lines":[{"group":"goes_ahead","category":"payments","words":"Refund a payment: up to €100.00 each"},{"group":"asks_first","category":"mail","words":"Send an email: as before"},{"group":"cant","category":"files","words":"No longer: delete files"}]"#, with: "")

private func switching(_ draft: String?) -> String {
    #"{"switching":{"n":4,"draft":\#(draft.map { #""\#($0)""# } ?? "null"),"at":"2026-11-24T01:00:00Z"}}"#
}

/// A taf's page that installs versions: tafs cloud's and KIFF's answers canned, the key's confirms and signatures recorded.
@MainActor
private final class Install {
    let cloud: CannedTransport
    let kiff: CannedTransport
    let model: TafPagesModel
    var acts: [KeyAct] = []
    var prompts: [String] = []
    var refreshed = 0

    init(cloud answers: [(Int, String)], kiff: [(Int, String)] = [], key: Error? = nil, sign: Error? = nil) {
        cloud = CannedTransport([(200, versions)] + answers)
        self.kiff = CannedTransport(kiff)
        model = TafPagesModel(cloud: CloudClient(transport: cloud, session: session), taf: "taf-1")
        model.account = AccountClient(transport: self.kiff, session: session)
        model.tafName = "Refunds"
        model.confirmWithKey = { [unowned self] act, prompt in
            acts.append(act); prompts.append(prompt)
            if let key { throw key }
            return Data(#"{"status":"confirmed"}"#.utf8)
        }
        model.signWithKey = { [unowned self] act, prompt in
            acts.append(act); prompts.append(prompt)
            if let sign { throw sign }
            return "assertion-1"
        }
        model.refreshTafs = { [unowned self] in refreshed += 1 }
    }

    var sent: [String] { cloud.sent.map { $0.method + " " + $0.path } }
    func version() async throws -> TafVersions.Version {
        await model.loadVersions()
        guard let v = model.versionList?.first(where: { $0.n == 4 }) else { throw Failure(description: "no version 4") }
        return v
    }
}

let tafVersionInstallMacTests: [Test] = [
    Test("Install this version with a Card: the switch begins, its Card is read, the key confirms what was shown, then it's live", awaiting: { @MainActor in
        let i = Install(cloud: [(200, switching("d1")), (200, switching("d1")), (200, #"{"live":4}"#), (200, versions)],
                        kiff: [(200, card), (200, card)])
        let v = try await i.version()
        let read = await i.model.install(v)
        try expectEqual(read?.n, 4)
        let shown = try await i.model.versionCard(v)
        try expectEqual(shown.version, "v7")
        let done = await i.model.useVersion(v, shownDraft: shown.version)
        guard case .live? = done else { throw Failure(description: "\(String(describing: done))") }
        try expectEqual(i.acts, [.confirmDraft(id: "d1", version: "v7")])
        try expectEqual(i.prompts, ["Use version 4 of Refunds, with its Card"])
        // The Card the key just confirmed is the yes: `…/live` goes without a signature of its own.
        try expectEqual(i.cloud.sent.first { $0.path.hasSuffix("/live") }?.headers[Passkeys.headerName], nil)
        try expectEqual(i.sent, ["GET /v1/tafs/taf-1/versions", "POST /v1/tafs/taf-1/versions/4/switch", "POST /v1/tafs/taf-1/versions/4/switch",
                                 "POST /v1/tafs/taf-1/versions/4/live", "GET /v1/tafs/taf-1/versions"])
        try expectEqual(i.refreshed, 1)
        try expectEqual(i.model.installing, nil)
        try expectEqual(i.model.versionError, nil)
    }),
    Test("Install this version with no Card: the key signs its …/live, which goes with the assertion, as the iPad's signed install", awaiting: { @MainActor in
        let i = Install(cloud: [(200, switching(nil)), (200, switching(nil)), (200, #"{"live":4}"#), (200, versions)])
        let v = try await i.version()
        let read = await i.model.install(v)
        try expectEqual(read, nil)
        try expectEqual(i.acts, [.installVersion(taf: "taf-1", n: 4)])
        try expectEqual(i.prompts, ["Use version 4 of Refunds"])
        try expectEqual(i.sent.last, "GET /v1/tafs/taf-1/versions")
        guard let live = i.cloud.sent.first(where: { $0.path == "/v1/tafs/taf-1/versions/4/live" }) else { throw Failure(description: "no install") }
        try expectEqual(live.method, "POST")
        try expectEqual(live.headers[Passkeys.headerName], "assertion-1")
        try expectEqual(live.body, Data())
        // Every install reads the tafs again (its next run may have moved), not only one that brought a Card.
        try expectEqual(i.refreshed, 1)
        // The key's sheet closed: nothing goes live, the switch is cancelled and nothing said.
        let closed = Install(cloud: [(200, switching(nil)), (200, #"{"cancelled":true}"#), (200, versions)], sign: CancellationError())
        let again = try await closed.version()
        let done = await closed.model.useVersion(again)
        try expectEqual(done, .closed)
        try expectEqual(closed.sent.contains("POST /v1/tafs/taf-1/versions/4/live"), false)
        try expectEqual(closed.sent.contains("DELETE /v1/tafs/taf-1/switching"), true)
    }),
    Test("a version a plain click installs: what it changes and its note, Install puts it live with no key and no assertion; Cancel cancels", awaiting: { @MainActor in
        // tafs cloud's switch answer: `change` beside `switching`.
        let tap = #"{"switching":{"n":4,"draft":null,"at":"2026-11-24T01:00:00Z"},"change":{"kind":"words","changed":["instructions"],"confirm":"tap"}}"#
        let i = Install(cloud: [(200, tap), (200, tap), (200, #"{"live":4}"#), (200, versions)])
        let v = try await i.version()
        let running = Task { await i.model.install(v) }
        var waited = 0
        while i.model.tapInstall == nil && waited < 200 { await Task.yield(); try await Task.sleep(nanoseconds: 5_000_000); waited += 1 }
        guard let prompt = i.model.tapInstall else { throw Failure(description: "no Install prompt") }
        try expectEqual(prompt.n, 4)
        try expect(prompt.message.hasPrefix(Words.app("version.tap_words")), "what it changes first")
        try expect(prompt.message.contains("Refunds up to €100"), "then the version's note")
        i.model.answerTapInstall(true)
        _ = await running.value
        try expect(i.acts.isEmpty, "no key")
        guard let live = i.cloud.sent.first(where: { $0.path == "/v1/tafs/taf-1/versions/4/live" }) else { throw Failure(description: "not installed") }
        try expectEqual(live.headers[Passkeys.headerName], nil)
        try expect(i.model.tapInstall == nil, "the prompt is gone")

        let c = Install(cloud: [(200, tap), (200, tap), (200, #"{"cancelled":true}"#), (200, versions)])
        let again = try await c.version()
        let cancelling = Task { await c.model.install(again) }
        waited = 0
        while c.model.tapInstall == nil && waited < 200 { await Task.yield(); try await Task.sleep(nanoseconds: 5_000_000); waited += 1 }
        c.model.answerTapInstall(false)
        _ = await cancelling.value
        try expectEqual(c.sent.contains("POST /v1/tafs/taf-1/versions/4/live"), false)
        try expectEqual(c.sent.contains("DELETE /v1/tafs/taf-1/switching"), true)
    }),
    Test("the key's sheet closed: the switch is cancelled and nothing goes live; a refused Card offers Draft its Card again", awaiting: { @MainActor in
        let closed = Install(cloud: [(200, switching("d1")), (200, #"{"cancelled":true}"#), (200, versions)], kiff: [(200, card)], key: CancellationError())
        let v = try await closed.version()
        let done = await closed.model.useVersion(v, shownDraft: "v7")
        try expectEqual(done, .closed)
        try expectEqual(closed.sent.contains("DELETE /v1/tafs/taf-1/switching"), true)
        try expectEqual(closed.sent.contains("POST /v1/tafs/taf-1/versions/4/live"), false)
        let stale = Install(cloud: [(200, switching("d1")), (200, versions)], kiff: [(200, card)], key: KIFFError.refused(status: 409, code: "card_revised"))
        let again = try await stale.version()
        _ = await stale.model.useVersion(again, shownDraft: "v7")
        try expectEqual(stale.model.staleCard, 4)
        try expect(stale.model.versionError?.hasPrefix("Version 4") == true, "the out-of-date line")
    }),
    Test("someone view-only, or a Mac without KIFF's client or the key, installs nothing and is sent to the phone", awaiting: { @MainActor in
        let i = Install(cloud: [])
        i.model.viewOnly = true
        let v = try await i.version()
        let read = await i.model.install(v)
        try expectEqual(read, nil)
        try expectEqual(i.sent, ["GET /v1/tafs/taf-1/versions"])
        let bare = TafPagesModel(cloud: CloudClient(transport: CannedTransport([]), session: session), taf: "taf-1")
        try expectEqual(bare.installsVersions, false)
    }),
    Test("a version's sheet draws KIFF's lines where the draft has them, as the approval card does, and never a Card struck through", awaiting: { @MainActor in
        let words = Words.load(folder: strings, preferred: ["en"])
        func drawn(_ json: String) throws -> Data? {
            let draft = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
            return Snapshot.bitmap(of: DraftCardsView(draft: draft).padding(20).frame(width: 520).environment(\.words, words),
                                   size: CGSize(width: 520, height: 520)).flatMap(Snapshot.png)
        }
        try expect(bare != card && !bare.contains("category_lines"), "the bare fixture has KIFF's lines left out")
        let withLines = try drawn(card)
        try expect(withLines != nil, "the sheet with KIFF's lines draws")
        // KIFF's lines are what's drawn: the Cards' own lines and what's taken away change nothing on the sheet.
        let otherCards = card.replacingOccurrences(of: "up to €100.00 each\"]", with: "up to €900.00 each\"]")
            .replacingOccurrences(of: #""retires":[{"id":"c9","current":{"lines":["Delete files"]}}]"#, with: #""retires":[]"#)
        try expect(otherCards != card, "the other fixture differs")
        try expectEqual(try drawn(otherCards), withLines)
        try expect(try drawn(bare) != withLines, "without KIFF's lines, the Cards' own are drawn")
        // Without them, a Card taken away has no panel: the sheet is the same with it and without it.
        let noRetires = bare.replacingOccurrences(of: #""retires":[{"id":"c9","current":{"lines":["Delete files"]}}]"#, with: #""retires":[]"#)
        try expect(noRetires != bare, "the fixture has a Card taken away")
        try expectEqual(try drawn(bare), try drawn(noRetires))
        // And such a version, KIFF's lines left out, is never offered to install: what it takes away would show nowhere.
        let unsaid = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(bare.utf8))
        try expect(unsaid.wordsMissing && !unsaid.drawable, "a version that takes a Card away without KIFF's lines")
        try expect(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(card.utf8)).installable, "with KIFF's lines it installs")
        // A sheet that would draw nothing gives no yes: no Card with a line, and none of KIFF's lines.
        let blank = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"d2","agent_id":"a","status":"draft","version":"v8","cards":[]}"#.utf8))
        try expect(blank.drawable && blank.drawsNothing && !blank.installable, "a blank version is read, and never installed")
        try expect(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(bare.utf8)).drawsNothing == false, "a Card with lines draws")
    }),
    Test("the screenshots: a version's Card, now and after, and the knob's change with Install this version", awaiting: { @MainActor in
        let folder = URL(fileURLWithPath: "build/screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let words = Words.load(folder: strings, preferred: ["en"])
        let i = Install(cloud: [(200, switching("d1"))], kiff: [(200, card)])
        let v = try await i.version()
        _ = await i.model.prepareSwitch(v)
        let draft = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(card.utf8))
        guard let sheet = Snapshot.bitmap(of: DraftCardsView(draft: draft).padding(20).frame(width: 520).environment(\.words, words), size: CGSize(width: 520, height: 520)),
              let png = Snapshot.png(sheet) else { throw Failure(description: "no PNG") }
        try png.write(to: folder.appendingPathComponent("version-card-en.png"))
        var knob = try JSONDecoder().decode(Knob.self, from: Data(knobAnswer.utf8))
        knob.pending = Knob.Pending(version: 4, changes: 2)
        let size = CGSize(width: 520, height: 200)
        guard let installs = Snapshot.bitmap(of: KnobPendingPanel(knob: knob, manages: true, pages: i.model).environment(\.words, words), size: size),
              let phone = Snapshot.bitmap(of: KnobPendingPanel(knob: knob, manages: true).environment(\.words, words), size: size),
              let installsPNG = Snapshot.png(installs) else { throw Failure(description: "no bitmap") }
        try expect(Snapshot.png(phone) != installsPNG, "Install this version only where this Mac installs")
        try installsPNG.write(to: folder.appendingPathComponent("knob-make-live-en.png"))
    }),
]
