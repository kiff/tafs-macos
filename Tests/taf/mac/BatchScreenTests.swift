import AppKit
import Foundation
import SwiftUI

// The batch's new screens, drawn as the run's screenshots beside their frames, light and dark:
// a taf's items as cards and one opened (design/typed-items-mockup frames 2 and 3), a run's result card with its record's
// count, and Talk: the button on a taf's chat, consent A, the call and Account › Voice (design/voice-f-mockup). Example
// data only: the items are the frames' own, in the served shape; the voice screens are answered from
// contracts/voice-call.json by a fake tafs cloud, and the call's socket is a fake one that sends nothing.

private let frameItems: [String] = [
    ##"{"schema":1,"taf":"taf-f1c70000000000000000","at":"2026-12-07T10:12:00Z","updated_at":"2026-12-07T10:12:00Z","version":{"n":1},"id":"case:sample_4821","kind":"case","kind_label":{"text":"Case","by":"taf"},"icon":"chat","title":{"text":"Refund for a torn jacket","by":"taf"},"state":{"code":"waiting_on_you","label":"Needs you","tone":"waiting_on_you"},"source":{"line":"From Léa Martin, by email · 10:12"},"preview":{"type":"text","text":"The jacket arrived torn. Can I get a refund?","by":"them"},"facts":[{"label":{"text":"Order","by":"taf"},"value":{"type":"text","text":"#4821"},"display":"#4821","card":true},{"label":{"text":"Amount","by":"taf"},"value":{"type":"money","amount_minor":6400,"currency":"EUR"},"display":"€64.00","card":true}],"steps":[{"text":"Message received","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"10:12"},{"text":"Order found","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"10:12"},{"text":"Your answer","by":"taf","state":{"code":"in_progress","label":"In progress","tone":"in_progress"},"current":true}],"steps_line":"2 of 3 done","refs":{"run":"run_sample_sample_4821"},"open":{"route":"item","id":"case:sample_4821"}}"##,
    ##"{"schema":1,"taf":"taf-f1c70000000000000000","at":"2026-12-07T10:12:00Z","updated_at":"2026-12-07T10:12:00Z","version":{"n":1},"id":"purchase:sample_shoes","kind":"purchase","kind_label":{"text":"Purchase","by":"taf"},"icon":"cart","title":{"text":"Trail running shoes, size 42","by":"taf"},"state":{"code":"in_progress","label":"On its way","tone":"in_progress"},"source":{"line":"Bought by Shop helper · Mon 14:02"},"headline":{"label":{"text":"Paid","by":"taf"},"value":{"type":"money","amount_minor":8900,"currency":"EUR"},"display":"€89.00"},"facts":[{"label":{"text":"Shop","by":"taf"},"value":{"type":"text","text":"running-shop.example"},"display":"running-shop.example","card":true},{"label":{"text":"Arrives","by":"taf"},"value":{"type":"text","text":"Fri 11 Dec"},"display":"Fri 11 Dec","card":true}],"steps":[{"text":"Ordered","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"Mon 14:02"},{"text":"Shipped","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"Tue 08:40"},{"text":"Delivered","by":"taf","state":{"code":"in_progress","label":"In progress","tone":"in_progress"},"current":true}],"steps_line":"2 of 3 done","refs":{"run":"run_sample_sample_shoes"},"open":{"route":"item","id":"purchase:sample_shoes"}}"##,
    ##"{"schema":1,"taf":"taf-f1c70000000000000000","at":"2026-12-07T10:12:00Z","updated_at":"2026-12-07T10:12:00Z","version":{"n":1},"id":"run_result:sample_week49","kind":"run_result","kind_label":{"text":"Weekly sales","by":"taf"},"icon":"chart","title":{"text":"Week 49","by":"taf"},"state":{"code":"done","label":"Done","tone":"done"},"source":{"line":"Made by Shop helper · Sun 20:00"},"headline":{"label":{"text":"Revenue","by":"taf"},"value":{"type":"money","amount_minor":431000,"currency":"EUR"},"display":"€4,310.00"},"facts":[{"label":{"text":"Orders","by":"taf"},"value":{"type":"count","n":87},"display":"87","card":true}],"preview":{"type":"table","by":"taf","columns":["Product","Sold","Revenue"],"rows":[["Wool scarf","31","€1,240"],["Linen shirt","22","€1,320"],["Canvas tote","34","€1,750"]]},"refs":{"run":"run_sample_sample_week49"},"open":{"route":"item","id":"run_result:sample_week49"}}"##,
    ##"{"schema":1,"taf":"taf-f1c70000000000000000","at":"2026-12-07T10:12:00Z","updated_at":"2026-12-07T10:12:00Z","version":{"n":1},"id":"invoice:sample_118","kind":"invoice","kind_label":{"text":"Invoice","by":"taf"},"icon":"document","title":{"text":"INV-2026-118 for Atelier Nord","by":"taf"},"state":{"code":"done","label":"Done","tone":"done","note":{"text":"Sent to their accounts address, as the job says.","by":"taf"}},"source":{"line":"Made by Shop helper · Mon 09:04"},"preview":{"type":"image","src":"/v1/tafs/taf-f1c70000000000000000/items/invoice%3Asample_118/preview","alt":"first page of the PDF"},"headline":{"label":{"text":"Total","by":"taf"},"value":{"type":"money","amount_minor":125000,"currency":"EUR"},"display":"€1,250.00"},"facts":[{"label":{"text":"Due","by":"taf"},"value":{"type":"text","text":"Fri 8 Jan 2027"},"display":"Fri 8 Jan 2027","card":true},{"label":{"text":"Client","by":"taf"},"value":{"type":"text","text":"Atelier Nord"},"display":"Atelier Nord","card":true},{"label":{"text":"Hours","by":"taf"},"value":{"type":"count","n":25},"display":"25","card":true},{"label":{"text":"Rate","by":"taf"},"value":{"type":"money","amount_minor":5000,"currency":"EUR"},"display":"€50.00","card":true}],"steps":[{"text":"Hours read from the sheet","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"Mon 09:02"},{"text":"PDF made","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"Mon 09:03"},{"text":"Sent to the client","by":"taf","state":{"code":"done","label":"Done","tone":"done"},"at_display":"Mon 09:04"}],"steps_line":"3 of 3 done","links":[{"text":"The invoice","host":"drive.google.com","url":"https://drive.google.com/"}],"refs":{"run":"run_sample_sample_118"},"open":{"route":"item","id":"invoice:sample_118"}}"##
]

@MainActor
private func shot<V: View>(_ view: V, _ name: String, width: CGFloat = 520, height fixed: CGFloat? = nil, dark: Bool) throws {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
    let drawn = view.padding(20).frame(width: width, alignment: .topLeading).background(Theme.background).environment(\.words, words)
    let height = fixed ?? max(120, ceil(NSHostingView(rootView: drawn).fittingSize.height))
    guard let bitmap = Snapshot.bitmap(of: drawn, size: CGSize(width: width, height: height), dark: dark),
          let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG for \(name)") }
    let folder = URL(fileURLWithPath: "build/screenshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try png.write(to: folder.appendingPathComponent("batch15-\(name)\(dark ? "-dark" : "").png"))
}

/// A screen drawn as it opens: in a window off screen, awaited between layouts (not the run loop turned inside the
/// test, which can't run the screen's own loading), until `ready` has held for half a second, so a chat that loads
/// itself and follows its messages to the end is drawn there.
@MainActor private func openedShot<V: View>(_ view: V, _ name: String, width: CGFloat, height: CGFloat, dark: Bool,
                                 ready: () -> Bool) async throws {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
    let drawn = view.padding(20).frame(width: width, height: height, alignment: .topLeading).background(Theme.background)
        .environment(\.words, words)
    let host = NSHostingView(rootView: drawn)
    host.frame = CGRect(x: 0, y: 0, width: width, height: height)
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: width, height: height),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.contentView = nil; window.close() }
    var held = 0
    for _ in 0..<200 where held < 10 {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 50_000_000)
        held = ready() ? held + 1 : 0
    }
    guard held >= 10 else { throw Failure(description: "\(name) never finished opening") }
    host.layoutSubtreeIfNeeded()
    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw Failure(description: "no bitmap for \(name)") }
    host.cacheDisplay(in: host.bounds, to: bitmap)
    guard let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG for \(name)") }
    let folder = URL(fileURLWithPath: "build/screenshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try png.write(to: folder.appendingPathComponent("batch15-\(name)\(dark ? "-dark" : "").png"))
}

private func voiceAnswer() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/voice-call.json"))
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let answer = root["answer"] as? [String: Any] else {
        throw Failure(description: "contracts/voice-call.json has no answer")
    }
    return answer
}

/// tafs cloud, answering the voice routes from the contract.
private final class VoiceCloud: Transport, @unchecked Sendable {
    var routes: [String: (Int, Data)] = [:]
    func answer(_ key: String, _ body: Any) throws { routes[key] = (200, try JSONSerialization.data(withJSONObject: body)) }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        let key = request.path.hasSuffix("/voice/session") ? "\(request.method) session" : "\(request.method) \(request.path)"
        return routes[key] ?? (404, Data("{}".utf8))
    }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        let (status, body) = try await send(request)
        return (status, body, nil)
    }
}

@MainActor private final class QuietLine: VoiceLine {
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?) {}
    func audio(_ pcm: Data) {}
    func close() {}
}

@MainActor private final class QuietDialer: VoiceDialer {
    weak var listener: VoiceLineListener?
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine { self.listener = listener; return QuietLine() }
}

@MainActor private final class QuietAudio: VoiceAudio {
    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool { true }
    func play(_ pcm: Data) {}
    func flush() {}
    func stop() {}
}

private let voiceSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

@MainActor private func voice(_ read: String, dialer given: QuietDialer? = nil) throws -> VoiceCalls {
    // Made here, on the main actor: Swift 5.7 builds a default argument off it.
    let dialer = given ?? QuietDialer()
    let c = try voiceAnswer()
    let cloud = VoiceCloud()
    try cloud.answer("GET /v1/me/voice", c[read] as Any)
    var start = (c["start"] as? [String: Any])?["answer"] as? [String: Any] ?? [:]
    start["url"] = "wss://voice.example.test"
    try cloud.answer("POST session", start)
    return VoiceCalls(cloud: { CloudClient(transport: cloud, session: voiceSession) }, dialer: { dialer }, audio: { QuietAudio() },
                      microphone: { true }, language: { "en-GB" }, notifications: NotificationCenter(), workspace: NotificationCenter(),
                      distributed: NotificationCenter(), isActive: { true })
}

/// contracts/home.json's first taf, named and in `state`: a taf as tafs cloud serves it.
private func homeTaf(_ name: String, _ state: String) throws -> Home.Taf {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/home.json"))) as? [String: Any]
    guard var first = ((root?["answer"] as? [String: Any])?["tafs"] as? [[String: Any]])?.first else {
        throw Failure(description: "contracts/home.json has no taf")
    }
    first["state"] = state
    first["name"] = name
    return try JSONDecoder().decode(Home.Taf.self, from: JSONSerialization.data(withJSONObject: first))
}

let tafBatchScreenMacTests: [Test] = [
    Test("the screenshots: the sidebar's taf rows with the mascot's still for each state (voice-f \"Home, ten tafs\"), light and dark", awaiting: { @MainActor in
        // The stills as the app bundles them (build.sh), from the pin.
        let folder = URL(fileURLWithPath: "build/mascot-stills")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for face in ["idle", "working", "needs-you", "calling"] {
            let still = folder.appendingPathComponent("mascot-\(face).png")
            try? FileManager.default.removeItem(at: still)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: ".shared/ios/Tafs/Assets.xcassets/mascot-\(face).imageset/mascot-\(face).png"), to: still)
        }
        let kept = TafRowMascot.folder
        TafRowMascot.folder = folder
        defer { TafRowMascot.folder = kept }
        let tafs = [try homeTaf("Inbox summaries", "working"), try homeTaf("Refunds", "waiting"), try homeTaf("Weekly sales", "idle")]
        for taf in tafs { try expect(TafRowMascot.still(taf.rowFace) != nil, "\(taf.rowFace): its still reads") }
        for dark in [false, true] {
            try shot(VStack(alignment: .leading, spacing: 14) {
                ForEach(tafs, id: \.name) { taf in
                    HStack(spacing: 12) {
                        TafRowMascot(taf: taf, size: 34)
                        Text(verbatim: taf.name).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    }
                }
            }, "taf-rows", width: 320, dark: dark)
        }
    }),
    Test("the screenshots: a taf's items as cards and one opened, beside typed-items frames 2 and 3, light and dark", awaiting: { @MainActor in
        let items = try frameItems.map { try JSONDecoder().decode(TafItem.self, from: Data($0.utf8)) }
        try expectEqual(items.count, 4)
        for dark in [false, true] {
            try shot(VStack(alignment: .leading, spacing: 14) { ForEach(items) { TafItemCardView(card: TafItemCard($0)) } },
                     "items", dark: dark)
            try shot(TafItemCardView(card: TafItemCard(items[3]), whole: true), "item-opened", dark: dark)
        }
    }),
    Test("the screenshots: a run's result card with its record's count under it, light and dark", awaiting: { @MainActor in
        let json = #"{"id":"result.r1","at":"2026-12-07T09:00:00Z","session":"s","run":"r1","from":"Its schedule","state":"waiting","result":{"kind":"list","title":"Refunds","spoken":{"short":"Three refunds went, 45 euros in all."},"body":{"items":["Order 4471: 15 euros","Order 4472: 15 euros","Order 4473: 15 euros"]}},"counted":"From the Record — done: 1 · waiting for you: 2"}"#
        let item = try JSONDecoder().decode(RunResult.self, from: Data(json.utf8))
        try expect(item.counted != nil, "the count reads")
        for dark in [false, true] { try shot(TafResultCard(item: item, download: nil), "result-counted", width: 640, dark: dark) }
    }),
    Test("the screenshots: Talk on a taf's chat, consent A, the call and Account › Voice, light and dark", awaiting: { @MainActor in
        let asking = try voice("consent_read")
        await asking.load()
        let dialer = QuietDialer()
        let given = try voice("consent_given", dialer: dialer)
        await given.load()
        given.surfaceShown(taf: "taf_cloud_1")
        await given.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expect(given.call != nil, "the call is open")
        // The relay answers: the socket opens and says it's listening, as in frame 11b, with the voice's note, labelled.
        dialer.listener?.lineOpened()
        dialer.listener?.lineText(#"{"type":"state","state":"listening"}"#)
        dialer.listener?.lineText(#"{"type":"note","text":"checking your inbox"}"#)
        // Talk's Calling still, as the app bundles it (build.sh), from the pin.
        let stills = URL(fileURLWithPath: "build/mascot-stills")
        try FileManager.default.createDirectory(at: stills, withIntermediateDirectories: true)
        let calling = stills.appendingPathComponent("mascot-calling.png")
        try? FileManager.default.removeItem(at: calling)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: ".shared/ios/Tafs/Assets.xcassets/mascot-calling.imageset/mascot-calling.png"), to: calling)
        let body = stills.appendingPathComponent("mascot-body-calling.png")
        try? FileManager.default.removeItem(at: body)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: ".shared/docs/brand/mascot/body/calling.png"), to: body)
        let keptStills = TafRowMascot.folder
        TafRowMascot.folder = stills
        defer { TafRowMascot.folder = keptStills }
        // A taf's chat after a call, as the mockup's "After the call", with Talk floating over its foot: a voice that's
        // ready to call (not the one in a call), and the chat's own read.
        let ready = try voice("consent_given", dialer: QuietDialer())
        await ready.load()
        ready.surfaceShown(taf: "taf_cloud_1")
        let thread = #"""
        {"items":[
         {"type":"message","message":{"id":"m1","from":"owner","at":"2026-12-11T09:00:00Z","text":"What came in this afternoon?"}},
         {"type":"message","message":{"id":"m2","from":"taf","at":"2026-12-11T09:00:05Z","text":"Three new emails: one refund, two invoices."}},
         {"type":"message","message":{"id":"m3","from":"owner","at":"2026-12-11T09:05:00Z","text":"Read me the refund one.","spoken":true}},
         {"type":"message","message":{"id":"m4","from":"voice","at":"2026-12-11T09:05:04Z","text":"It's from Acme, asking for a refund on order 4821.","spoken":true}}
        ]}
        """#
        // One model per shot, each loaded with its own answer: a shot whose run loop turns lets an earlier view's `.task`
        // load again, and a shared model's one answer then runs out (the dark shot drew the load error).
        let turnsChat = { CoachModel(cloud: CloudClient(transport: CannedTransport([(200, thread)]), session: Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)),
                              taf: Coach(id: "taf_cloud_1", name: "Inbox summaries"), sleep: { _ in }) }
        // The same after a longer chat, more than its window holds, opened at its newest: the room above the thread's end
        // is what keeps the last line clear of Talk.
        var long = (1...6).flatMap { n -> [String] in
            [#"{"type":"message","message":{"id":"t\#(n)a","from":"owner","at":"2026-12-11T08:\#(10 + n):00Z","text":"Anything new on invoice \#(4800 + n)?"}}"#,
             #"{"type":"message","message":{"id":"t\#(n)b","from":"taf","at":"2026-12-11T08:\#(10 + n):05Z","text":"Invoice \#(4800 + n) was paid this morning, and the receipt is filed with the others in Finance."}}"#]
        }
        long += [#"{"type":"message","message":{"id":"m3","from":"owner","at":"2026-12-11T09:05:00Z","text":"Read me the refund one.","spoken":true}}"#,
                 #"{"type":"message","message":{"id":"m4","from":"voice","at":"2026-12-11T09:05:04Z","text":"It's from Acme, asking for a refund on order 4821. They say the parcel came damaged, and they'd like the money back rather than a new one.","spoken":true}}"#]
        let longChat = { CoachModel(cloud: CloudClient(transport: CannedTransport([(200, #"{"items":["# + long.joined(separator: ",") + "]}")]),
                                                     session: Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)),
                                  taf: Coach(id: "taf_cloud_1", name: "Inbox summaries"), sleep: { _ in }) }
        // Not loaded here: the chat's own `.task` loads it, as when it opens, so its messages arrive and it follows them to
        // the end (the shot turns the run loop until they have).
        for dark in [false, true] {
            try shot(TalkSlot(target: TalkTarget(voice: given, cloudID: "taf_cloud_1", name: "Inbox summaries")), "talk", dark: dark)
            try shot(VoiceConsentSheet(voice: asking), "voice-consent", dark: dark)
            try shot(VoiceCallScreen(voice: given).frame(height: 660), "voice-call", width: 460, dark: dark)
            // The moving mascot mid-motion (this Mac may have Reduce Motion on, which the call above then shows as the
            // still): Talk's at buttonFace, and the call's at callFace with Calling's rings at callFrame, 0.6 s in, at the
            // top of a bob, the first ring 0.6 s into its 1.6 s.
            try shot(HStack(alignment: .center, spacing: 40) {
                MovingMascot(state: .calling, face: CGFloat(MascotTiming.buttonFace), frozenAt: 0.6)
                MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame), frozenAt: 0.6)
            }, "mascot-moving", width: 460, dark: dark)
            let chat = turnsChat()
            await chat.load()
            try shot(CoachView(model: chat, embedded: true, talk: TalkTarget(voice: ready, cloudID: "taf_cloud_1", name: "Inbox summaries")),
                     "chat-turns", width: 620, height: 560, dark: dark)
            // The call made small: its bar over the chat, under the taf's name, then muted (the mockup's "During the call,
            // made small").
            given.makeSmall(true)
            let during = turnsChat()
            await during.load()
            try shot(CoachView(model: during, embedded: true, talk: TalkTarget(voice: given, cloudID: "taf_cloud_1", name: "Inbox summaries")),
                     "chat-small", width: 620, height: 560, dark: dark)
            given.mute(true)
            let muted = turnsChat()
            await muted.load()
            try shot(CoachView(model: muted, embedded: true, talk: TalkTarget(voice: given, cloudID: "taf_cloud_1", name: "Inbox summaries")),
                     "chat-muted", width: 620, height: 560, dark: dark)
            given.mute(false)
            given.makeSmall(false)
            let opening = longChat()
            try await openedShot(CoachView(model: opening, embedded: true, talk: TalkTarget(voice: ready, cloudID: "taf_cloud_1", name: "Inbox summaries")),
                                 "chat-long", width: 620, height: 560, dark: dark) {
                if case .loaded = opening.state { return true }
                return false
            }
            try shot(VoiceAboutSheet(voice: given) {}, "voice-about", dark: dark)
            try shot(VoiceAccountGroup(voice: given), "account-voice", dark: dark)
        }
        given.hangUp()
        given.close()
    }),
]
