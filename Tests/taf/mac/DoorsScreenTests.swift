import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let refunds = #"{"kiff_agent":"agent_refunds","id":"taf-1","name":"Refunds","color":1,"state":"working"}"#

@MainActor
private func doors(_ answers: [(Int, String)]) -> (DoorsModel, CannedTransport) {
    let transport = CannedTransport(answers)
    let model = DoorsModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
    model.retryDelays = [0, 0]
    return (model, transport)
}

/// A transport that answers in turn from `answers`, except a read of the doors started after `holdNextRead()`: that one
/// waits until the test lets it go, then answers `held`. It's a read still on its way when a change is sent.
private final class HeldRead: Transport, @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [(Int, String)]
    private var held: (Int, String)?
    private var waiting: CheckedContinuation<Void, Never>?
    private var holdingStarted = false
    init(_ answers: [(Int, String)]) { queued = answers }

    /// The next read of the doors waits, then answers this.
    func holdNextRead(_ answer: (Int, String)) { lock.lock(); held = answer; holdingStarted = false; lock.unlock() }

    /// The held read has been sent.
    var started: Bool { lock.lock(); defer { lock.unlock() }; return holdingStarted }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        lock.lock()
        if request.method == "GET", let answer = held {
            held = nil
            holdingStarted = true
            lock.unlock()
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in lock.lock(); waiting = c; lock.unlock() }
            return (answer.0, Data(answer.1.utf8))
        }
        defer { lock.unlock() }
        let (status, body) = queued.isEmpty ? (500, "") : queued.removeFirst()
        return (status, Data(body.utf8))
    }

    /// Lets the held read answer, once it's waiting.
    func release() async {
        while true {
            lock.lock(); let c = waiting; waiting = nil; lock.unlock()
            if let c { c.resume(); return }
            await Task.yield()
        }
    }
}

/// A taf's doors read once (`doorPage`, door d1 and knock k1 shown), then `answers` in turn.
@MainActor
private func shownDoors(then answers: [(Int, String)]) async -> (DoorsModel, HeldRead) {
    let transport = HeldRead([(200, doorPage)] + answers)
    let model = DoorsModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
    model.retryDelays = [0, 0]
    await model.load()
    return (model, transport)
}

// As Android's `aReadBegunBeforeAChangeNeverWipesWhatTheChangeSaid` (tafs#2657): a knock's push, the Dial or a screen
// starts a read, the owner removes a door, and the removal answers first. The older read must not bring the door back.
private let readBegunBeforeAChange: Test = Test("aReadBegunBeforeAChangeNeverWipesWhatTheChangeSaid: a door removed while a read was on its way stays removed", awaiting: { @MainActor in
    let (model, transport) = await shownDoors(then: [(200, #"{"removed":"d1"}"#)])
    try expectEqual(model.doors.map(\.id), ["d1"])
    transport.holdNextRead((200, doorPage))
    let read = Task { await model.load() }
    while !transport.started { await Task.yield() }
    await model.remove(model.doors[0])
    try expectEqual(model.doors.map(\.id), [])
    // The older read lands after the removal: dropped, the door still gone.
    await transport.release()
    await read.value
    try expectEqual(model.doors.map(\.id), [])  // the read begun before the removal is dropped
    try expectEqual(model.error, nil)
    // A read begun after the change is drawn as ever.
    transport.holdNextRead((200, doorPage))
    let after = Task { await model.load() }
    await transport.release()
    await after.value
    try expectEqual(model.doors.map(\.id), ["d1"])
})

private let readBegunDuringAChange: Test = Test("a read begun while a change is on its way (during the key's prompt for an API door's removal) is dropped too", awaiting: { @MainActor in
    let api = #"{"doors":[{"id":"a1","app":"api","kind":"api","label":"Acme ERP","open":true,"address":"/v1/doors/a1/work","proof":"proven","how":"by its key","keys":[],"today":0,"limit":20,"resting":false}],"apps":[],"knocks":[]}"#
    let transport = HeldRead([(200, api), (200, #"{"removed":"a1"}"#)])
    let model = DoorsModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
    model.retryDelays = [0, 0]
    await model.load()
    try expectEqual(model.doors.map(\.id), ["a1"])
    var read: Task<Void, Never>?
    // The key's prompt is up: a read starts, and tafs cloud answers it before the removal lands.
    model.signWithKey = { _, _ in
        transport.holdNextRead((200, api))
        read = Task { await model.load() }
        while !transport.started { await Task.yield() }
        return "assertion"
    }
    await model.remove(model.doors[0])
    try expectEqual(model.doors.map(\.id), [])
    await transport.release()
    await read?.value
    try expectEqual(model.doors.map(\.id), [])  // the read begun during the removal is dropped
})

private let readBegunBeforeARefusedChange: Test = Test("a read begun before a refused change neither clears the change's refusal nor puts its own failure over it", awaiting: { @MainActor in
    let tooMany = (429, #"{"error":"rate_limited"}"#)
    let words = "That's a lot of messages in a few minutes. Wait a little, then send it again: nothing was sent."
    // The read lands with a page: the refusal stays.
    let (model, transport) = await shownDoors(then: [tooMany])
    transport.holdNextRead((200, doorPage))
    let read = Task { await model.load() }
    while !transport.started { await Task.yield() }
    await model.answer(model.openKnocks[0], "ignore")
    try expectEqual(model.error, words)
    await transport.release()
    await read.value
    try expectEqual(model.error, words)  // the older read didn't clear it
    // The read keeps failing: its "couldn't be read" doesn't replace the refusal either.
    let (failing, stuck) = await shownDoors(then: [tooMany, (503, ""), (503, "")])
    stuck.holdNextRead((503, ""))
    let failed = Task { await failing.load() }
    while !stuck.started { await Task.yield() }
    await failing.answer(failing.openKnocks[0], "ignore")
    await stuck.release()
    await failed.value
    try expectEqual(failing.error, words)  // the older read's failure is dropped too
})

/// Each read-race test is its own value: in one array literal with the rest, Swift 5.7 takes too long to type-check it.
private let coveredItemsLeftOut = Test("a knock, held reply or writer on a drawn case is drawn only on its thread, on every screen; the lists stay whole, and one on a case not drawn stays", awaiting: { @MainActor in
    let rw = ##""words":{"line":"Rae wrote a reply to Ben.","send":"Send","discard":"Don't send","prompt":"Send this reply to Ben","changed":"Changed."}"##
    let uw = ##""words":{"line":"Rae can't do what Ben asked.","reply":"Answer them yourself","ignore":"Ignore","prompt":"Send your answer to Ben","changed":"Nothing was sent."}"##
    let page = ##"{"doors":[],"apps":[],"knocks":[{"id":"k1","door":"email","app":"email","from":"ana@northwind.example","proof":"pass","text":"Hi","at":"2026-12-06T10:00:00Z","state":"open","case":"c-ana"},{"id":"k2","door":"email","app":"email","from":"bo@example.com","proof":"pass","text":"Hi","at":"2026-12-06T10:01:00Z","state":"open","case":"c-not-listed"}],"replies":[{"run":"run2","door":"email","to":"Ben","subject":"Order 4471","text":"Hi","text_sha256":"h",\##(rw),"case":"c-ben"}],"unanswered":[{"run":"run4","door":"email","to":"Ben","cant_do":"no_app",\##(uw),"case":"c-ben-2"},{"run":"run5","door":"email","to":"Cy","cant_do":"no_app",\##(uw)}]}"##
    let row = { (id: String) in #"{"id":"\#(id)","door":"email","from":"a@b.example","status":"waiting_on_you","at":"2026-12-06T10:00:00.000Z","messages":1,"actions":[]}"# }
    let list = #"{"cases":["# + [row("c-ana"), row("c-ben"), row("c-ben-2")].joined(separator: ",") + "]}"
    let one = #"{"cases":["# + row("c-ben") + "]}"
    let (model, _) = doors([(200, page), (200, list), (200, one)])
    // The cases with the doors: every screen leaves the covered items out from the first draw, the lists whole.
    await model.loadWithCases()
    try expectEqual(model.knocks.map(\.id), ["k1", "k2"])
    try expectEqual(model.openKnocks.map(\.id), ["k2"])
    try expectEqual(model.shownReplies.map(\.run), [])
    try expectEqual(model.shownUnanswered.map(\.run), ["run5"])
    // A case that leaves the list: its knock shows again at the next draw.
    await model.loadCases()
    try expectEqual(model.openKnocks.map(\.id), ["k1", "k2"])
})

let tafDoorsMacTests: [Test] = [readBegunBeforeAChange, readBegunDuringAChange, readBegunBeforeARefusedChange, coveredItemsLeftOut] + [
    Test("the doors are read again quietly when a read fails; only one that keeps failing says so", awaiting: { @MainActor in
        let (flaky, transport) = doors([(503, ""), (200, doorPage)])
        await flaky.load()
        try expectEqual(transport.sent.count, 2)
        try expectEqual(flaky.loaded, true)
        try expectEqual(flaky.error, nil)
        try expectEqual(flaky.openKnocks.map(\.id), ["k1"])
        // One door of each app: email is taken, so WhatsApp and SMS can still be added.
        try expectEqual(flaky.addable.map(\.id), ["whatsapp", "sms"])
        let (down, _) = doors([(503, ""), (503, ""), (503, "")])
        await down.load()
        try expectEqual(down.loaded, false)
        try expectEqual(down.error, "The doors couldn't be read just now. They're tried again when you come back here.")
    }),
    Test("a knock's answer: Pair reads the doors again, Ignore takes it away, too many says so in the app's words", awaiting: { @MainActor in
        let (model, transport) = doors([(200, doorPage), (200, #"{"state":"paired"}"#), (200, doorPage), (200, #"{"state":"done"}"#), (429, #"{"error":"rate_limited"}"#)])
        await model.load()
        let knock = model.openKnocks[0]
        await model.answer(knock, "pair")
        try expectEqual(transport.sent.map(\.method), ["GET", "POST", "GET"])
        await model.answer(knock, "ignore")
        try expectEqual(model.knocks.map(\.id), ["k2"])
        await model.answer(knock, "ignore")
        try expectEqual(model.error, "That's a lot of messages in a few minutes. Wait a little, then send it again: nothing was sent.")
    }),
    Test("a case action tafs cloud refuses reads the case again and keeps the refusal's words; a signed action with no signed act here sends nothing", awaiting: { @MainActor in
        let lean = #"{"id":"c1","door":"email","from":"a@b.example","status":"handled","at":"2026-12-06T01:00:00.000Z","actions":[{"id":"archive","label":"Archive"},{"id":"later","label":"Later","signed":true,"prompt":"p"}]}"#
        let (model, transport) = doors([(409, #"{"error":"action_not_offered","words":"That can't be done on this thread now."}"#), (200, lean)])
        let view = try AccountClient.decoder.decode(DoorCase.self, from: Data(lean.utf8))
        let taken = await model.act(view, view.actions[0], text: nil)
        try expect(!taken, "refused")
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/tafs/taf-1/cases/c1/actions", "GET /v1/tafs/taf-1/cases/c1"])
        try expectEqual(model.openCase?.id, "c1")
        try expectEqual(model.error, "That can't be done on this thread now.")
        let before = transport.sent.count
        let signedTaken = await model.act(view, view.actions[1], text: nil)
        try expect(!signedTaken, "a signed action this build can't sign")
        try expectEqual(transport.sent.count, before)
    }),
    Test("a Slack door with its channel's subscription isn't removed from this Mac, which has no planque connection to stop it", awaiting: { @MainActor in
        let slack = ##"{"doors":[{"id":"s1","app":"slack","kind":"slack","label":"Slack","open":true,"address":"#support","proof":"proven","how":"h","keys":[],"today":0,"limit":20,"resting":false,"grant":"g1","channel":"C1","trigger":"t1"}],"apps":[],"knocks":[]}"##
        let (model, transport) = doors([(200, slack)])
        await model.load()
        await model.remove(model.doors[0])
        try expectEqual(transport.sent.count, 1)
        try expectEqual(model.doors.count, 1)
        try expectEqual(model.error, "Start from Connected apps on this Mac first. Slack's subscription must be stopped before removing its door.")
    }),
    Test("a taf's held reply shows on Needs you whether KIFF's held list was read or not (its knocks alone wouldn't)", awaiting: { @MainActor in
        let page = try AccountClient.decoder.decode(Home.Page.self, from: Data(#"{"tafs":[{"kiff_agent":"agent_refunds","id":"taf-1","name":"Refunds","color":1,"state":"working","doors":[{"app":"email","open":true,"knocks":2,"replies":1,"reply_line":"A reply waits for you"}]}]}"#.utf8))
        let transport = CannedTransport([(503, ""), (503, ""), (503, "")])
        let needsYou = NeedsYouModel(account: AccountClient(transport: transport, session: session), route: .phoneOrPasskey)
        await needsYou.load()
        guard case .unread = needsYou.state else { throw Failure(description: "the held list read") }
        let view = NeedsYouView(model: needsYou, tafs: page.tafs, now: Date(timeIntervalSince1970: 1_794_679_800))
            .environment(\.words, Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]))
        // The held reply's row avatar, in the taf's colour, is drawn under the unread line. One host
        // is drawn again until it shows, the run loop turned between: a runner can lay out the
        // scrolled content a turn later than a Mac at a desk.
        let wanted = Palette.tafColor(1)
        // The taf's colour by its hue and strength, not its exact numbers: a Mac's own display profile (macOS 12's
        // "Color LCD") shifts each channel by up to about 20 (E51255 is drawn as F8004A), while the hue stays within a degree
        // or two. A runner's virtual screen keeps the drawn numbers, so either way the hue is the taf's.
        func hueAndSaturation<N: BinaryInteger>(_ value: N) -> (Double, Double) {
            let rgb = Int(value)
            let r = Double((rgb >> 16) & 0xFF) / 255, g = Double((rgb >> 8) & 0xFF) / 255, b = Double(rgb & 0xFF) / 255
            let high = max(r, g, b), low = min(r, g, b), span = high - low
            guard span > 0 else { return (0, 0) }
            var hue: Double
            if high == r { hue = (g - b) / span } else if high == g { hue = (b - r) / span + 2 } else { hue = (r - g) / span + 4 }
            hue = (hue * 60).truncatingRemainder(dividingBy: 360)
            return (hue < 0 ? hue + 360 : hue, span / high)
        }
        let (wantedHue, wantedSaturation) = hueAndSaturation(wanted)
        func shows(_ bitmap: NSBitmapImageRep) -> Bool {
            for y in stride(from: 0, to: 900, by: 2) {
                for x in stride(from: 0, to: 980, by: 2) {
                    for got in Snapshot.hexes(bitmap, x: x, y: y) {
                        let (hue, saturation) = hueAndSaturation(got)
                        let apart = abs(hue - wantedHue)
                        if min(apart, 360 - apart) <= 6, saturation >= wantedSaturation * 0.8 { return true }
                    }
                }
            }
            return false
        }
        let drawn = Snapshot.settled(of: view, size: CGSize(width: 980, height: 900), until: shows)
        // What was drawn, for the run's screenshots either way.
        if let drawn, let png = Snapshot.png(drawn) {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: "build/screenshots"), withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: "build/screenshots/needs-you-knocks-en.png"))
        }
        // When it isn't seen, what was read at the avatar, and the bitmap's own shape, say why.
        let read = drawn.map { bitmap in
            [(48, 140), (60, 146), (52, 156)].map { Snapshot.hexes(bitmap, x: $0.0, y: $0.1).map { String(format: "%06X", $0) }.joined(separator: "/") }.joined(separator: " ")
                + " | \(bitmap.pixelsWide)x\(bitmap.pixelsHigh) of \(Int(bitmap.size.width))x\(Int(bitmap.size.height)), \(bitmap.bitsPerSample) bits, "
                + "format \(bitmap.bitmapFormat.rawValue), \(bitmap.colorSpace.localizedName ?? "?")"
        } ?? "nothing drawn"
        try expect(drawn.map(shows) == true, "the held reply's taf row is drawn (read \(read), wanted \(String(format: "%06X", wanted)))")
    }),
    Test("the screenshot: a door's own screen, with who may give it work and a knock waiting", awaiting: { @MainActor in
        let (model, _) = doors([(200, doorPage), (200, doorPage)])
        await model.load()
        let taf = try AccountClient.decoder.decode(Home.Taf.self, from: Data(refunds.utf8))
        let view = DoorScreen(taf: taf, doors: model, doorID: "d1", myEmail: "you@acme.example", close: {})
            .environment(\.words, Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]))
        guard let bitmap = Snapshot.bitmap(of: view, size: CGSize(width: 480, height: 620)), let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG") }
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: "build/screenshots"), withIntermediateDirectories: true)
        try png.write(to: URL(fileURLWithPath: "build/screenshots/doors-en.png"))
    }),
    Test("WhatsApp's door: tafs cloud's page in the sign-in sheet, only its own return taken, then the door made with Meta's code", awaiting: { @MainActor in
        let added = #"{"door":{"id":"d9","app":"whatsapp","kind":"whatsapp","label":"WhatsApp","open":true,"address":"+34 600 000 000","proof":"proven","how":"Checks the number","keys":[],"today":0,"limit":50,"resting":false}}"#
        let (model, transport) = doors([(200, doorPage), (201, added)])
        await model.load()
        guard let whatsapp = model.addable.first(where: { $0.kind == "whatsapp" }) else { throw Failure(description: "no WhatsApp") }
        let sheet = SignupSheet { page, scheme in
            let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
            return URL(string: "\(scheme)://doors/whatsapp?taf=taf-1&state=\(state)&code=c9&phone_number_id=p1&waba_id=w1")!
        }
        model.signupSheet = sheet
        let door = await model.addWhatsApp(whatsapp)
        try expect(door != nil, "the door is added")
        try expectEqual(sheet.opened.first?.host, "cloud.tafs.kiff.dev")
        try expectEqual(sheet.opened.first?.path, "/doors/whatsapp/connect")
        try expectEqual(sheet.schemes, ["tafs"])
        let post = transport.sent.last
        try expectEqual(post?.method, "POST")
        try expectEqual(post?.path, "/v1/tafs/taf-1/doors")
        let body = (try? JSONSerialization.jsonObject(with: post?.body ?? Data())) as? [String: String]
        try expectEqual(body, ["app": "whatsapp", "code": "c9", "phone_number_id": "p1", "waba_id": "w1"])
        try expectEqual(model.error, nil)
    }),
    Test("WhatsApp's door: a return with another state adds nothing and says the signup didn't finish; a closed sheet says nothing", awaiting: { @MainActor in
        let (model, transport) = doors([(200, doorPage)])
        await model.load()
        guard let whatsapp = model.addable.first(where: { $0.kind == "whatsapp" }) else { throw Failure(description: "no WhatsApp") }
        model.signupSheet = SignupSheet { _, scheme in URL(string: "\(scheme)://doors/whatsapp?taf=taf-1&state=not-mine&code=c9")! }
        let none = await model.addWhatsApp(whatsapp)
        try expect(none == nil, "nothing added")
        try expectEqual(model.error, "WhatsApp's signup didn't finish.")
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 0)
        model.signupSheet = SignupSheet { _, _ in throw AppSignIn.Failure.closed }
        let closed = await model.addWhatsApp(whatsapp)
        try expect(closed == nil, "nothing added")
        try expectEqual(model.error, nil)
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 0)
    }),
]

/// The sign-in sheet as a test drives it: it answers the page it's opened with as told, and keeps what it was opened with.
@MainActor
private final class SignupSheet: KIFFSheet {
    let answer: (URL, String) throws -> URL
    private(set) var opened: [URL] = []
    private(set) var schemes: [String] = []
    init(_ answer: @escaping (URL, String) throws -> URL) { self.answer = answer }

    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        opened.append(url)
        schemes.append(callbackScheme)
        return try answer(url, callbackScheme)
    }
}
