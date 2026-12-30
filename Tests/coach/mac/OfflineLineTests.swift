import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let twoChats = #"{"chats":[{"session":"s1","started":"2026-11-13T09:00:00Z","updated":"2026-11-13T10:00:00Z","title":"Refunds"},{"session":"s2","started":"2026-11-14T09:00:00Z","updated":"2026-11-14T10:00:00Z","title":"Invoices"}]}"#
private let thread = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?","session":"s2"}}]}"#
private let answered = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?","session":"s2"}},{"type":"message","message":{"id":"m2","from":"owner","text":"Book Friday","session":"s2"}},{"type":"message","message":{"id":"m3","from":"taf","text":"Booked for Friday.","session":"s2"}}]}"#

/// The first send of a message held until the test lets it go, then answered as the test says; a later send answered as
/// `sent`, a read of the chat as `chat`, by what each asks and not by turn; everything else goes to `inner`. For what's done to
/// a chat while a waiting message is on its way.
private final class HeldSend: Transport, @unchecked Sendable {
    let inner: CannedTransport
    private let sent: String
    private let chat: String
    private var waiting: CheckedContinuation<(Int, String), Never>?
    private var held = false
    private(set) var asked = false
    /// The sends of a message after the held one.
    private(set) var laterPosts = 0
    init(_ inner: CannedTransport, sent: String, chat: String) { self.inner = inner; self.sent = sent; self.chat = chat }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        if request.method == "POST", request.path.hasSuffix("/messages"), held {
            laterPosts += 1
            return (200, Data(sent.utf8))
        }
        if request.method == "GET", request.path.contains("/conversation"), held { return (200, Data(chat.utf8)) }
        if request.method == "POST", request.path.hasSuffix("/messages"), !held {
            held = true
            let (status, body) = await withCheckedContinuation { (go: CheckedContinuation<(Int, String), Never>) in
                waiting = go
                asked = true
            }
            if status < 0 { throw URLError(.notConnectedToInternet) }
            return (status, Data(body.utf8))
        }
        return try await inner.send(request)
    }

    func letGo(_ status: Int, _ body: String = "") {
        waiting?.resume(returning: (status, body))
        waiting = nil
    }
}

/// Coach read, open on its newest chat (s2), the internet as `here` says; it's back on when the test ends.
@MainActor
private func offlineCoach(_ answers: [(Int, String)]) async -> (CoachModel, CannedTransport) {
    let transport = CannedTransport([(200, setupAnswer), (200, twoChats), (200, thread)] + answers)
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in })
    await model.load()
    return (model, transport)
}

// The one quiet line above a chat's box with no internet (design/no-internet-mockup, approved 23 December), in the shared
// words: none with the internet; "You can keep writing" without it; "they go by themselves" while a message waits.

let coachOfflineLineMacTests: [Test] = [
    Test("no internet: one quiet line, and the words say what waits goes by itself; with the internet, none", awaiting: { @MainActor in
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(Internet.line(here: true, waiting: 0, words: words), nil)
        try expectEqual(Internet.line(here: true, waiting: 2, words: words), nil)
        try expectEqual(Internet.line(here: false, waiting: 0, words: words), "No internet. You can keep writing.")
        try expectEqual(Internet.line(here: false, waiting: 1, words: words), "No internet. Your messages go by themselves when it's back.")
        // The app's watch: what the network says is what the line reads, set once each way.
        Internet.shared.set(false)
        try expectEqual(Internet.shared.here, false)
        Internet.shared.set(true)
        try expectEqual(Internet.shared.here, true)
    }),
    Test("with no internet a message waits in its chat, nothing is sent, and Don't send gives its words back first", awaiting: { @MainActor in
        let (model, transport) = await offlineCoach([])
        Internet.shared.set(false)
        let before = transport.sent.count
        model.draft = "Book Friday"
        await model.send()
        try expectEqual(transport.sent.count, before)
        try expectEqual(model.waitingHere.map(\.text), ["Book Friday"])
        try expectEqual(model.draft, "")
        model.draft = "and Monday"
        model.dontSend(model.waitingHere[0].id)
        try expectEqual(model.waitingHere.isEmpty, true)
        try expectEqual(model.draft, "Book Friday\nand Monday")
        Internet.shared.set(true)
    }),
    Test("back online, what waited goes under its own id, and the chat is read again so Coach's answer shows by itself", awaiting: { @MainActor in
        let (model, transport) = await offlineCoach([(200, #"{"session":"s2","new_session":false,"message":{"id":"m2"}}"#), (200, answered), (200, answered), (200, answered)])
        Internet.shared.set(false)
        model.draft = "Book Friday"
        await model.send()
        let id = model.waitingHere.first?.id ?? ""
        Internet.shared.set(true)
        await model.sendWaiting()
        for _ in 0..<200 where !(model.waitingHere.isEmpty && transport.sent.count >= 5) { try await Task.sleep(nanoseconds: 1_000_000) }
        let post = transport.sent.first { $0.method == "POST" && $0.path.hasSuffix("/messages") }
        let body = post.flatMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] } ?? [:]
        try expectEqual(body["text"] as? String, "Book Friday")
        try expectEqual(body["client_message_id"] as? String, id)
        try expectEqual(body["session"] as? String, "s2")
        try expectEqual(model.waitingHere.isEmpty, true)
        let after = transport.sent.drop { !($0.method == "POST" && $0.path.hasSuffix("/messages")) }.dropFirst()
        try expect(after.contains { $0.method == "GET" && $0.path.contains("/conversation") }, "the chat read again after it went")
    }),
    Test("refused when it goes, its words come back to its box with why, and nothing waits", awaiting: { @MainActor in
        let (model, _) = await offlineCoach([(400, #"{"error":"too_long"}"#)])
        Internet.shared.set(false)
        model.draft = "Book Friday"
        await model.send()
        Internet.shared.set(true)
        await model.sendWaiting()
        for _ in 0..<200 where !model.waitingHere.isEmpty { try await Task.sleep(nanoseconds: 1_000_000) }
        try expectEqual(model.waitingHere.isEmpty, true)
        try expectEqual(model.draft, "Book Friday")
        try expect(model.stopped != nil, "why it didn't go is said")
    }),
    Test("with no internet Coach's Approve is off, the Card's step and the phone's ask alike, with the line that says why (sources)") {
        let card = try String(contentsOfFile: "Sources/App/coach/SetupApprovalCard.swift")
        try expect(card.contains(".disabled(model.answering != nil || !internet.here)\n                        .accessibilityIdentifier(\"approval.card-step.approve\")"), "the Card's step off")
        try expect(card.contains("busy: model.answering != nil || !internet.here)"), "the phone's ask off")
        try expect(card.contains("Text(words.line(\"chat.offline.approve\"))"), "why, in the shared words")
        try expect(card.components(separatedBy: "                offlineApprove\n").count - 1 == 2, "said under each Approve")
    },
    Test("a taf's own chat holds what's written with no internet the same way, and sends it to that taf once it's back", awaiting: { @MainActor in
        let tafThread = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"Ready when you are.","session":"s7"}}]}"#
        let transport = CannedTransport([(200, tafThread), (200, #"{"session":"s7","new_session":false,"message":{"id":"m2"}}"#), (200, tafThread), (200, tafThread)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-refunds", name: "Refunds"), sleep: { _ in })
        await model.load()
        Internet.shared.set(false)
        let before = transport.sent.count
        model.draft = "Refund order 4410"
        await model.send()
        try expectEqual(transport.sent.count, before)
        try expectEqual(model.waitingHere.map(\.text), ["Refund order 4410"])
        Internet.shared.set(true)
        await model.sendWaiting()
        for _ in 0..<200 where !model.waitingHere.isEmpty { try await Task.sleep(nanoseconds: 1_000_000) }
        let post = transport.sent.first { $0.method == "POST" && $0.path.hasSuffix("/messages") }
        try expectEqual(post?.path, "/v1/tafs/taf-refunds/messages")
        try expectEqual(model.waitingHere.isEmpty, true)
    }),
    Test("what waits anywhere is known to the window: a message waiting makes closing, signing out and changing the language ask, and Don't send ends it", awaiting: { @MainActor in
        let (model, _) = await offlineCoach([])
        Internet.shared.set(false)
        let before = WaitingAnywhere.shared.any
        model.draft = "Book Friday"
        await model.send()
        let waiting = WaitingAnywhere.shared.any
        model.dontSend(model.waitingHere.first?.id ?? "")
        Internet.shared.set(true)
        // Read first, then said: a failure leaves nothing waiting behind it for the next test to send.
        try expectEqual(before, false)
        try expectEqual(waiting, true)
        try expectEqual(WaitingAnywhere.shared.any, false)
    }),
    Test("closing, signing out and changing the language each ask once while something waits, their keep first, in the shared words (sources)") {
        let base = try String(contentsOfFile: "Sources/App/base/Internet.swift")
        try expect(base.contains("guard WaitingAnywhere.shared.any else { return .terminateNow }"), "closing asks only while something waits")
        try expect(base.contains("return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow"), "Keep open first keeps tafs open")
        try expect(try String(contentsOfFile: "Sources/App/entry/TafsApp.swift").contains("@NSApplicationDelegateAdaptor(TafsAppDelegate.self) private var appDelegate"), "every build has the delegate")
        try expect(try String(contentsOfFile: "Sources/App/approvals/PushToken.swift").contains("final class PushAppDelegate: TafsAppDelegate {"), "a push build's delegate asks too")
        let shell = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift")
        try expect(shell.contains("if WaitingAnywhere.shared.any { signOutLosesWaiting = true } else { Task { await signOut() } }"), "sign-out asks first")
        let picker = try String(contentsOfFile: "Sources/App/account/LanguagePicker.swift")
        try expect(picker.contains("if WaitingAnywhere.shared.any { losesWaiting = row.code } else { chooser?.choose(row.code) }"), "the language asks first")
        let words = try String(contentsOfFile: ".shared/app/strings/en/chat.json") + (try String(contentsOfFile: ".shared/app/strings/en/alert.json"))
        for ask in [WaitingAnywhere.Ask.close, .signOut, .language] {
            for key in [ask.keys.said, ask.keys.keep, ask.keys.anyway] { try expect(words.contains("\"\(key)\""), "\(key) in the shared words") }
        }
    },
    Test("a message that waited shows once once it's gone and the chat is read again: the thread's copy, never beside a pending one or its waiting bubble", awaiting: { @MainActor in
        let (model, transport) = await offlineCoach([(200, #"{"session":"s2","new_session":false,"message":{"id":"m2"}}"#), (200, answered), (200, answered), (200, answered)])
        Internet.shared.set(false)
        model.draft = "Book Friday"
        await model.send()
        Internet.shared.set(true)
        await model.sendWaiting()
        for _ in 0..<200 where !(model.waitingHere.isEmpty && transport.sent.count >= 5) { try await Task.sleep(nanoseconds: 1_000_000) }
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "the chat isn't read") }
        let inThread = page.items.filter { if case .message(let m, _) = $0 { return m.text == "Book Friday" } else { return false } }.count
        let drawn = inThread + (model.pending?.text == "Book Friday" ? 1 : 0) + model.waitingHere.filter { $0.text == "Book Friday" }.count
        try expectEqual(inThread, 1)
        try expectEqual(drawn, 1)
    }),
    Test("while a waiting message is on its way, one written meanwhile waits behind it and goes next, and Don't send can't take back the one on its way; lost again, both wait, in order", awaiting: { @MainActor in
        for lost in [false, true] {
            let went = #"{"session":"s2","new_session":false,"message":{"id":"m9"}}"#
            let inner = CannedTransport([(200, setupAnswer), (200, twoChats), (200, thread)])
            let held = HeldSend(inner, sent: went, chat: answered)
            let model = CoachModel(cloud: CloudClient(transport: held, session: session), sleep: { _ in })
            await model.load()
            Internet.shared.set(false)
            model.draft = "Book Friday"
            await model.send()
            let first = model.waitingHere.first?.id ?? ""
            Internet.shared.set(true)
            let sending = Task { await model.sendWaiting() }
            for _ in 0..<500 where !held.asked { try await Task.sleep(nanoseconds: 1_000_000) }
            model.draft = "And Saturday"
            await model.send()
            model.dontSend(first)
            let during = model.waitingHere.map(\.text)
            if lost { Internet.shared.set(false) }
            held.letGo(lost ? -1009 : 200, lost ? "" : went)
            await sending.value
            // The internet's own watch may have begun the sending, so the outcome is waited for, not the call: sent, until the
            // box is empty; lost, a moment for the stubbed send to end, since nothing changes then.
            for _ in 0..<300 where lost || !model.waitingHere.isEmpty { try await Task.sleep(nanoseconds: 1_000_000) }
            let after = model.waitingHere.map(\.text)
            let posts = held.laterPosts
            // Read first, then said, and clean: a failure leaves nothing waiting for the next test.
            for w in model.waitingHere { model.dontSend(w.id) }
            Internet.shared.set(true)
            try expectEqual(during, ["Book Friday", "And Saturday"])
            if lost {
                try expectEqual(after, ["Book Friday", "And Saturday"])
            } else {
                try expectEqual(after, [])
                try expectEqual(posts, 1)
            } 
            if lost {
                try expectEqual(posts, 0)
            }
        }
    }),
    Test("while a waiting message is on its way, its bubble says it's sending with no Don't send; one written meanwhile offers Don't send, which takes it out before it can go", awaiting: { @MainActor in
        let went = #"{"session":"s2","new_session":false,"message":{"id":"m9"}}"#
        let held = HeldSend(CannedTransport([(200, setupAnswer), (200, twoChats), (200, thread)]), sent: went, chat: answered)
        let model = CoachModel(cloud: CloudClient(transport: held, session: session), sleep: { _ in })
        await model.load()
        Internet.shared.set(false)
        model.draft = "Book Friday"
        await model.send()
        let first = model.waitingHere.first?.id ?? ""
        Internet.shared.set(true)
        let sending = Task { await model.sendWaiting() }
        for _ in 0..<500 where !held.asked { try await Task.sleep(nanoseconds: 1_000_000) }
        let goingShown = model.waitingShown(first)
        model.draft = "And Saturday"
        await model.send()
        let second = model.waitingHere.last?.id ?? ""
        let secondShown = model.waitingShown(second)
        model.dontSend(second)
        let afterDontSend = model.waitingHere.map(\.text)
        held.letGo(200, went)
        await sending.value
        for _ in 0..<300 where !model.waitingHere.isEmpty { try await Task.sleep(nanoseconds: 1_000_000) }
        let left = model.waitingHere.map(\.text)
        let posts = held.laterPosts
        for w in model.waitingHere { model.dontSend(w.id) }
        try expectEqual(goingShown, WaitingShown(label: "common.sending", dontSend: false))
        try expectEqual(secondShown, WaitingShown(label: "chat.queued.waiting", dontSend: true))
        try expectEqual(afterDontSend, ["Book Friday"])
        try expectEqual(left, [])
        try expectEqual(posts, 0)
    }),
]
