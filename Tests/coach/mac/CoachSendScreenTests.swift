import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let before = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?"}}]}"#
private let working = #"{"working":true,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?"}},{"type":"message","message":{"id":"m9","from":"owner","text":"Connect Qonto"}}]}"#
private let answered = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?"}},{"type":"message","message":{"id":"m9","from":"owner","text":"Connect Qonto"}},{"type":"message","message":{"id":"m10","from":"taf","text":"Done."}}]}"#

/// 2026-11-14T18:00:00Z, when the tests' person sends.
private let sendTime = Date(timeIntervalSince1970: 1_794_679_200)

/// Answers as canned, and does something first when a report is sent: the person signing out
/// while it goes.
private final class SigningOutTransport: Transport, @unchecked Sendable {
    let canned: CannedTransport
    var whileReporting: () async -> Void = {}
    /// Runs while any request is on its way, by its path.
    var whileSending: (String) async -> Void = { _ in }
    init(_ answers: [(Int, String)]) { canned = CannedTransport(answers) }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        if request.path.hasSuffix("/report") { await whileReporting() }
        await whileSending(request.path)
        return try await canned.send(request)
    }
}

@MainActor
private func make(_ answers: [(Int, String)]) async -> (CoachModel, CannedTransport, () -> [TimeInterval]) {
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, before)] + answers)
    var slept: [TimeInterval] = []
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { slept.append($0) }, now: { sendTime })
    await model.load()
    return (model, transport, { slept })
}

let coachSendMacTests: [Test] = [
    Test("words steered while Coach works come back only to the conversation they were written in", awaiting: { @MainActor in
        let atWork = #"{"working":{"session":"s1","run":"run-7"},"items":[{"type":"message","message":{"id":"m1","from":"owner","kind":"message","text":"Find a blue chair","session":"s1"}}]}"#
        // Loaded at work; then the conversation opened meanwhile, and the steer that fails.
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, atWork), (200, before), (500, "{}")])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        try expectEqual(model.steerableRun, "run-7")
        model.draft = "Under 200 euros"
        var opened = false
        transport.whileSending = { path in
            guard !opened, path.hasSuffix("/steer") else { return }
            opened = true
            await model.open(chat: "s5")
        }
        await model.send()
        try expect(transport.canned.sent.contains { $0.path.hasSuffix("/steer") }, "it steered")
        try expectEqual(model.draft, "")
        try expectEqual(model.steerNotice, nil)
        // the words wait for the next new conversation: the one they were written in, before any chat, can't be opened again
        model.newChat()
        try expectEqual(model.draft, "Under 200 euros")
    }),
    Test("a Retry goes only to the conversation it was written in: one opened while it reads the thread gets nothing", awaiting: { @MainActor in
        // Loaded; the send that fails; then the conversation opened meanwhile, and Retry's own read.
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (500, #"{"error":"down"}"#),
                                             (200, before), (200, before), (200, sentAnswer)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        model.draft = "Connect Qonto"
        await model.send()
        try expect(model.pending?.failed != nil, "not sent: Retry is offered")
        var opened = false
        transport.whileSending = { path in
            guard !opened, !path.contains("/messages") else { return }
            opened = true
            await model.open(chat: "s5")
        }
        await model.retry()
        try expectEqual(transport.canned.sent.filter { $0.method == "POST" }.count, 1)
        // nothing in the box of the conversation opened
        try expectEqual(model.draft, "")
        // the words wait for the next new conversation: the one they were written in, before any chat, can't be opened again
        model.newChat()
        try expectEqual(model.draft, "Connect Qonto")
    }),
    Test("Allow sends the message only to the conversation it was written in: one opened while AI use is allowed gets nothing", awaiting: { @MainActor in
        // Loaded; the send refused for the consent; then the conversation opened meanwhile, and the consent's own answer.
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (403, consentRefusal),
                                             (200, before), (200, "{}"), (200, sentAnswer)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        model.draft = "Connect Qonto"
        await model.send()
        try expect(model.consent != nil, "AI use is asked for")
        var opened = false
        transport.whileSending = { path in
            guard !opened, path == "/v1/me/ai-consent" else { return }
            opened = true
            await model.open(chat: "s5")
        }
        await model.allowAI()
        let posts = transport.canned.sent.filter { $0.method == "POST" }.map(\.path)
        try expectEqual(posts, ["/v1/tafs/taf-coach/messages", "/v1/me/ai-consent"])
        // the words wait for the next new conversation: the one they were written in, before any chat, can't be opened again
        model.newChat()
        try expectEqual(model.draft, "Connect Qonto")
    }),
    Test("a sent message stays in view until the thread has it, and the thread is followed until Coach is done", awaiting: { @MainActor in
        let (model, transport, slept) = await make([(200, sentAnswer), (200, working), (200, answered)])
        model.draft = "  Connect Qonto "
        try expectEqual(model.canSend, true)
        await model.send()
        try expectEqual(model.draft, "")
        try expectEqual(model.pending, nil)
        try expectEqual(transport.sent.map(\.method), ["GET", "GET", "GET", "POST", "GET", "GET"])
        // One wait, as `Backoff.answer`'s first: 2 seconds with its jitter.
        try expectEqual(slept().count, 1)
        try expect(slept().allSatisfy { (1.6...2.4).contains($0) }, "the first wait backs off from 2 s: \(slept())")
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "not loaded") }
        try expectEqual(page.items.count, 3)
        try expectEqual(page.working, false)
    }),
    Test("following stops after 30 reads when no answer comes", awaiting: { @MainActor in
        let (model, transport, slept) = await make([(200, sentAnswer)] + Array(repeating: (200, working), count: 40))
        model.draft = "Connect Qonto"
        await model.send()
        try expectEqual(transport.sent.filter { $0.path.hasSuffix("/conversation") }.count, 1 + CoachModel.followAtMost)
        try expectEqual(slept().count, CoachModel.followAtMost)
    }),
    Test("nothing is sent for an empty box, or while the last message is still going", awaiting: { @MainActor in
        let (model, transport, _) = await make([])
        for text in ["", "   "] {
            model.draft = text
            try expectEqual(model.canSend, false)
            await model.send()
        }
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 0)
    }),
    Test("a message that didn't go stays with tafs cloud's reason, and Retry sends the same words", awaiting: { @MainActor in
        let (model, transport, _) = await make([(409, #"{"error":"halted","words":"Halted: nothing runs until it's resumed."}"#), (200, before), (200, sentAnswer), (200, answered)])
        model.draft = "Connect Qonto"
        await model.send()
        try expectEqual(model.pending, CoachModel.Pending(text: "Connect Qonto", at: sendTime, failed: "Halted: nothing runs until it's resumed.", id: nil))
        await model.retry()
        try expectEqual(model.pending, nil)
        let posts = transport.sent.filter { $0.method == "POST" }
        try expectEqual(posts.count, 2)
        try expectEqual(posts[0].body, posts[1].body)
    }),
    Test("AI use is asked for in tafs cloud's words; Allow sends the version read, then the message", awaiting: { @MainActor in
        let (model, transport, _) = await make([(403, consentRefusal), (200, "{}"), (200, sentAnswer), (200, answered)])
        model.draft = "Connect Qonto"
        await model.send()
        try expectEqual(model.consent?.words.title, "Your data and the AI")
        try expectEqual(transport.sent.filter { $0.method == "POST" }.map(\.path), ["/v1/tafs/taf-coach/messages"])
        await model.allowAI()
        try expectEqual(model.consent, nil)
        try expectEqual(transport.sent.filter { $0.method == "POST" }.map(\.path),
                        ["/v1/tafs/taf-coach/messages", "/v1/me/ai-consent", "/v1/tafs/taf-coach/messages"])
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[4].body), ["version": "3"])
        try expectEqual(model.pending, nil)
    }),
    Test("no key gives the AI consent: Return answers nothing, and Esc is Not now") {
        try expect(ConsentKeys.allow == nil, "Allow has no key")
        try expect(ConsentKeys.notNow == .cancelAction, "Esc is Not now")
        try expect(ConsentKeys.notNow != .defaultAction, "Return is not Not now either")
    },
    Test("a sheet that closes late after Allow doesn't mark the message in flight as failed", awaiting: { @MainActor in
        // After Allow the message is taken, but the thread doesn't have it yet.
        let (model, transport, _) = await make([(403, consentRefusal), (200, "{}"), (200, sentAnswer)] + Array(repeating: (200, before), count: 31))
        model.draft = "Connect Qonto"
        await model.send()
        await model.allowAI()
        try expectEqual(model.pending?.failed, nil)
        try expectEqual(model.pending?.id, "m9")
        model.declineAI()
        try expectEqual(model.pending?.failed, nil)
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 3)
        await model.retry()
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 3)
    }),
    Test("Retry after a lost answer sends nothing twice: the thread already has the message", awaiting: { @MainActor in
        let arrived = #"{"working":false,"items":[{"type":"message","message":{"id":"m9","at":"2026-11-14T18:00:02Z","from":"owner","text":"Connect Qonto"}},{"type":"message","message":{"id":"m10","at":"2026-11-14T18:00:30Z","from":"taf","text":"Done."}}]}"#
        let (model, transport, _) = await make([(504, ""), (200, arrived)])
        model.draft = "Connect Qonto"
        await model.send()
        // tafs cloud sent no words or error: its status line, as the iPad's CloudError.
        try expectEqual(model.pending?.failed, "tafs cloud answered 504")
        await model.retry()
        try expectEqual(model.pending, nil)
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 1)
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "not loaded") }
        try expectEqual(page.items.count, 2)
    }),
    Test("the same words sent before this try, or by Coach, don't stop a Retry", awaiting: { @MainActor in
        let old = #"{"working":false,"items":[{"type":"message","message":{"id":"m0","at":"2026-11-14T17:00:00Z","from":"owner","text":"Connect Qonto"}}]}"#
        let (model, transport, _) = await make([(504, ""), (200, old), (200, sentAnswer), (200, answered)])
        model.draft = "Connect Qonto"
        await model.send()
        await model.retry()
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 2)
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[{"type":"message","message":{"at":"2026-11-14T18:00:05Z","from":"taf","text":"Connect Qonto"}}]}"#.utf8))
        try expectEqual(page.hasPersonsLast("Connect Qonto", since: sendTime), false)
    }),
    Test("Not now allows nothing and sends nothing more; the message stays unsent", awaiting: { @MainActor in
        let (model, transport, _) = await make([(403, consentRefusal)])
        model.draft = "Connect Qonto"
        await model.send()
        model.declineAI()
        try expectEqual(model.consent, nil)
        try expectEqual(model.pending?.failed, "")
        try expectEqual(transport.sent.filter { $0.method == "POST" }.count, 1)
        try expect(!transport.sent.contains { $0.path == "/v1/me/ai-consent" }, "no consent was sent")
    }),
    Test("Coach's box is kept for each conversation: another opens with its own, and going back finds its words", awaiting: { @MainActor in
        let chats = #"{"chats":[{"session":"s1","started":"2026-11-13T09:00:00Z","updated":"2026-11-13T10:00:00Z","title":"Old"},{"session":"s2","started":"2026-11-14T09:00:00Z","updated":"2026-11-14T10:00:00Z","title":"New"}]}"#
        let transport = CannedTransport([(200, setupAnswer), (200, chats), (200, before), (200, before), (200, before)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        try expectEqual(model.chat, "s2")
        model.draft = "for s2"
        await model.open(chat: "s1")
        // another conversation opens with its own box
        try expectEqual(model.draft, "")
        model.draft = "for s1"
        model.newChat()
        // a new one too
        try expectEqual(model.draft, "")
        model.draft = "for a new one"
        await model.open(chat: "s2")
        // back to s2: its words are there
        try expectEqual(model.draft, "for s2")
        await model.open(chat: "s1")
        try expectEqual(model.draft, "for s1")
        model.newChat()
        try expectEqual(model.draft, "for a new one")
        model.signedOut()
        // a sign-out leaves no one's words
        try expectEqual(model.boxes, [:])
    }),
    Test("words typed while a new conversation's first message is on its way follow it once tafs cloud names it", awaiting: { @MainActor in
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (200, sentAnswer), (200, answered)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        model.newChat()
        model.draft = "Connect Qonto"
        var typed = false
        transport.whileSending = { path in
            guard !typed, path.hasSuffix("/messages") else { return }
            typed = true
            model.draft = "and Gmail"
        }
        await model.send()
        try expectEqual(model.chat, "s1")
        try expectEqual(model.draft, "and Gmail")
    }),
    Test("a new conversation left before its first message is answered keeps its own box: the next new one opens empty", awaiting: { @MainActor in
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (200, sentAnswer)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        model.newChat()
        model.draft = "Connect Qonto"
        var left = false
        transport.whileSending = { path in
            guard !left, path.hasSuffix("/messages") else { return }
            left = true
            model.draft = "and Gmail"
            model.newChat()
        }
        await model.send()
        try expectEqual(model.fresh, true)
        // the second new conversation opens empty
        try expectEqual(model.draft, "")
        // the first, once named, has what was typed after Send
        try expectEqual(model.boxes["chat:s1"], "and Gmail")
    }),
    Test("Improve on a taf keeps its own box, and never another taf's", awaiting: { @MainActor in
        let (model, _, _) = await make([])
        model.improve(CoachModel.Improving(id: "taf-1", name: "Refunds"))
        model.draft = "refund up to 500"
        model.improve(CoachModel.Improving(id: "taf-2", name: "Invoices"))
        // another taf's Improve opens empty
        try expectEqual(model.draft, "")
        model.newChat()
        // a plain new conversation too
        try expectEqual(model.draft, "")
        model.improve(CoachModel.Improving(id: "taf-1", name: "Refunds"))
        try expectEqual(model.draft, "refund up to 500")
    }),
    Test("a first message that didn't go keeps its words once its new conversation is left", awaiting: { @MainActor in
        let (model, _, _) = await make([(500, #"{"error":"down"}"#)])
        model.newChat()
        model.draft = "Chase my overdue invoices"
        await model.send()
        try expect(model.pending?.failed != nil, "not sent")
        model.newChat()
        // the next new conversation opens with its words
        try expectEqual(model.draft, "Chase my overdue invoices")
    }),
    Test("a message refused for want of a plan comes back to its box before anything typed since", awaiting: { @MainActor in
        let noPlan = #"{"error":"no_plan","words":"Choose a plan to start your tafs."}"#
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (402, noPlan)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        model.draft = "Connect Qonto"
        var typed = false
        transport.whileSending = { path in
            guard !typed, path.hasSuffix("/messages") else { return }
            typed = true
            model.draft = "and Gmail"
        }
        await model.send()
        try expectEqual(model.planNeeded, "Choose a plan to start your tafs.")
        // the words sent first, then what was typed since: nothing dropped
        try expectEqual(model.draft, "Connect Qonto\nand Gmail")
    }),
    Test("Coach opens on its newest chat, as the iPad's loadSetupThread", awaiting: { @MainActor in
        let chats = #"{"chats":[{"session":"s1","started":"2026-11-13T09:00:00Z","updated":"2026-11-13T10:00:00Z","title":"Old"},{"session":"s2","started":"2026-11-14T09:00:00Z","updated":"2026-11-14T10:00:00Z","title":"New"}]}"#
        let transport = CannedTransport([(200, setupAnswer), (200, chats), (200, before)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in })
        await model.load()
        try expectEqual(model.chat, "s2")
        try expectEqual(transport.sent.map(\.path), ["/v1/setup", "/v1/tafs/taf-coach/chats", "/v1/tafs/taf-coach/conversation/s2"])
    }),
    Test("a new conversation reads nothing, keeps what's typed, and its first message asks for a new chat it then goes on in", awaiting: { @MainActor in
        let (model, transport, _) = await make([(200, sentAnswer), (200, answered)])
        model.draft = "Connect Qonto"
        model.newChat()
        try expectEqual(model.fresh, true)
        try expectEqual(model.isEmpty, true)
        try expectEqual(model.draft, "Connect Qonto")
        try expectEqual(transport.sent.count, 3)
        await model.send()
        let sent = try JSONSerialization.jsonObject(with: transport.sent[3].body) as? [String: Any]
        // Its own id (client_message_id), so tafs cloud takes it once; the rest names the new chat.
        try expect(UUID(uuidString: sent?["client_message_id"] as? String ?? "") != nil, "it carries its own id")
        let body = sent.map { NSDictionary(dictionary: $0.filter { $0.key != "client_message_id" }) }
        try expectEqual(body, ["text": "Connect Qonto", "new_chat": true, "new_chat_after_handover": true])
        try expectEqual(model.chat, "s1")
        try expectEqual(model.fresh, false)
        try expectEqual(transport.sent[4].path, "/v1/tafs/taf-coach/conversation/s1")
        try expectEqual(model.target, ChatTarget(session: "s1", newChatAfterHandover: true))
    }),
    Test("a message to a chat that handed a taf over goes on in the new chat tafs cloud started", awaiting: { @MainActor in
        let moved = #"{"session":"s7","new_session":true,"message":{"id":"m9"}}"#
        let (model, transport, _) = await make([(200, sentAnswer), (200, answered), (200, moved), (200, answered)])
        model.newChat()
        model.draft = "Connect Qonto"
        await model.send()
        try expectEqual(model.chat, "s1")
        model.draft = "And Gmail"
        await model.send()
        try expectEqual(model.chat, "s7")
        try expectEqual(transport.sent.last?.path, "/v1/tafs/taf-coach/conversation/s7")
    }),
    Test("Coach on a taf: a new conversation that improves it, its words in the box, its first message to improve", awaiting: { @MainActor in
        // tafs cloud's improve route answers no message id: the sent message is found by its words.
        let improved = #"{"setup":"taf-coach","session":"s1","new_session":true}"#
        let arrived = #"{"working":false,"items":[{"type":"message","message":{"id":"s1.in","at":"2026-11-14T18:00:02Z","from":"owner","text":"Why was the refund held?"}},{"type":"message","message":{"id":"s1.2","at":"2026-11-14T18:00:20Z","from":"taf","text":"It went over its limit."}}]}"#
        let (model, transport, _) = await make([(200, improved), (200, arrived)])
        let refunds = CoachModel.Improving(id: "taf-1", name: "Refunds")
        model.ask(about: refunds, words: "Why was the refund held?", mayUseCoach: true, manages: true)
        try expectEqual(model.improving, refunds)
        try expectEqual(model.fresh, true)
        try expectEqual(model.draft, "Why was the refund held?")
        try expectEqual(model.isEmpty, true)
        try expectEqual(model.chatIsEmpty, false)
        await model.send()
        try expectEqual(transport.sent[3].path, "/v1/tafs/taf-1/improve")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[3].body), ["text": "Why was the refund held?"])
        try expectEqual(model.improving, nil)
        try expectEqual(model.chat, "s1")
        try expectEqual(transport.sent[4].path, "/v1/tafs/taf-coach/conversation/s1")
        try expectEqual(model.pending, nil)
        try expectEqual(model.working, false)
        model.draft = "And now?"
        try expectEqual(model.canSend, true)
    }),
    Test("asking Coach about a taf is only for someone who may use Coach and manages the taf, as the iPad's askCoachAbout", awaiting: { @MainActor in
        let (model, _, _) = await make([])
        let refunds = CoachModel.Improving(id: "taf-1", name: "Refunds")
        model.ask(about: refunds, words: "Why?", mayUseCoach: false, manages: true)
        model.ask(about: refunds, words: "Why?", mayUseCoach: true, manages: false)
        try expectEqual(model.improving, nil)
        try expectEqual(model.draft, "")
    }),
    Test("asked before Coach is read, the improvement and its words wait, and start once Coach is read", awaiting: { @MainActor in
        let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, before)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        let refunds = CoachModel.Improving(id: "taf-1", name: "Refunds")
        model.ask(about: refunds, words: "Why was the refund held?", mayUseCoach: true, manages: true)
        try expectEqual(model.draft, "Why was the refund held?")
        await model.load()
        try expectEqual(model.improving, refunds)
        try expectEqual(model.fresh, true)
        try expectEqual(model.draft, "Why was the refund held?")
    }),
    Test("a sent message with no id is found by its words, and goes after two minutes in any case, as the iPad's SentMessages", {
        let page = try AccountClient.decoder.decode(Thread.Page.self, from: Data(#"{"items":[{"type":"message","message":{"id":"a","at":"2026-11-14T18:00:02Z","from":"owner","text":"Hi"}},{"type":"message","message":{"id":"b","at":"2026-11-14T18:00:03Z","from":"taf","text":"Hello"}}]}"#.utf8))
        try expectEqual(page.hasPersons("Hi", since: sendTime.addingTimeInterval(-120)), true)
        try expectEqual(page.hasPersons("Hello", since: sendTime.addingTimeInterval(-120)), false)
        try expectEqual(page.hasPersons("Hi", since: sendTime.addingTimeInterval(10)), false)
        try expectEqual(CoachModel.kept, 120)
    }),
    Test("an example on a taf's start sends as it is; New taf leaves the taf", awaiting: { @MainActor in
        let (model, transport, _) = await make([(200, sentAnswer), (200, answered)])
        model.improve(CoachModel.Improving(id: "taf-1", name: "Refunds"))
        model.newChat()
        try expectEqual(model.improving, nil)
        try expectEqual(model.chatIsEmpty, true)
        model.improve(CoachModel.Improving(id: "taf-1", name: "Refunds"))
        model.draft = "kept"
        await model.send(example: "How is it going?")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[3].body), ["text": "How is it going?"])
        try expectEqual(model.draft, "kept")
    }),
    Test("a report says sent or already, tafs cloud's words, a gone answer, or the app's own line", awaiting: { @MainActor in
        let kept = { (new: Bool) in #"{"report":{"id":"r1","at":"2026-11-15T10:00:00Z","new":\#(new)}}"# }
        let (model, transport, _) = await make([(200, kept(true)), (200, kept(false)), (429, #"{"error":"too_many","words":"Too many reports just now."}"#),
                                                (404, #"{"error":"not_found"}"#), (500, #"{"error":"internal"}"#)])
        let answer = Thread.Message(id: "m10", at: nil, from: "taf", kind: "message", text: "Done.", session: "s1")
        let r1 = await model.report(answer, reason: .wrong, note: "  ")
        try expectEqual(r1, .sent)
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[3].body), ["reason": "wrong", "session": "s1"])
        let r2 = await model.report(answer, reason: .wrong, note: "")
        try expectEqual(r2, .already)
        let r3 = await model.report(answer, reason: .wrong, note: "")
        try expectEqual(r3, .failed("Too many reports just now."))
        let r4 = await model.report(answer, reason: .wrong, note: "")
        try expectEqual(r4, .failed("This answer isn't on tafs cloud any more."))
        let r5 = await model.report(answer, reason: .wrong, note: "")
        try expectEqual(r5, .failed("It didn't reach KIFF. Try again."))
        let unsent = Thread.Message(id: nil, at: nil, from: "taf", kind: "message", text: "Done.")
        let r6 = await model.report(unsent, reason: .wrong, note: "")
        try expectEqual(r6, .failed("This answer can't be reported from here."))
    }),
    Test("a report answered after the person signed out says so, as the iPad's accountGeneration guard", awaiting: { @MainActor in
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before),
                                             (200, #"{"report":{"id":"r1","at":"2026-11-15T10:00:00Z","new":true}}"#)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        transport.whileReporting = { await MainActor.run { model.signedOut() } }
        let answer = Thread.Message(id: "m1", at: nil, from: "taf", kind: "message", text: "What should your taf do?")
        let outcome = await model.report(answer, reason: .wrong, note: "")
        try expectEqual(outcome, .failed("You signed out."))
    }),
    Test("Previous conversations' reads answered after sign-out are dropped, as the iPad's accountGeneration guard", awaiting: { @MainActor in
        let chats = #"{"chats":[{"session":"s1","started":"2026-11-13T09:00:00Z","updated":"2026-11-13T10:00:00Z","title":"Refunds"}]}"#
        let transport = SigningOutTransport([(200, setupAnswer), (200, noChats), (200, before), (200, chats), (200, answered)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, now: { sendTime })
        await model.load()
        transport.whileSending = { _ in await MainActor.run { model.signedOut() } }
        await model.loadChats()
        try expectEqual(model.chats, [])
        await model.open(chat: "s1")
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "not loaded") }
        try expectEqual(page.items.count, 1)
        try expectEqual(model.notReopened, nil)
        try expectEqual(transport.canned.sent.map(\.path).suffix(2), ["/v1/tafs/taf-coach/chats", "/v1/tafs/taf-coach/conversation/s1"])
    }),
    Test("a past chat that can't be reopened keeps the page shown and says why, as the iPad's loadSetupThread", awaiting: { @MainActor in
        let (model, _, _) = await make([(500, #"{"error":"busy"}"#), (200, answered)])
        await model.open(chat: "s1")
        try expectEqual(model.chat, "s1")
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "not loaded") }
        try expectEqual(page.items.count, 1)
        try expectEqual(model.notReopened, "busy")
        // Try again reads it, and the why goes.
        await model.open(chat: "s1")
        guard case .loaded(_, let read) = model.state else { throw Failure(description: "not loaded") }
        try expectEqual(read.items.count, 3)
        try expectEqual(model.notReopened, nil)
    }),
    Test("Start a new taf opens a new conversation, Coach open or not yet read, as the iPad's startNewTaf", awaiting: { @MainActor in
        let (open, transport, _) = await make([])
        open.draft = "kept"
        open.startNewTaf()
        try expectEqual(open.fresh, true)
        try expectEqual(open.isEmpty, true)
        try expectEqual(open.draft, "kept")
        try expectEqual(transport.sent.count, 3)
        // Asked before Coach is read: Coach opens on a new conversation once it's read.
        let unread = CoachModel(cloud: CloudClient(transport: CannedTransport([(200, setupAnswer), (200, noChats), (200, before)]), session: session), sleep: { _ in })
        unread.startNewTaf()
        await unread.load()
        try expectEqual(unread.fresh, true)
        try expectEqual(unread.isEmpty, true)
    }),
    Test("Previous conversations lists Coach's chats and reopens one, read by its session", awaiting: { @MainActor in
        let chats = #"{"chats":[{"session":"s1","started":"2026-11-13T09:00:00Z","updated":"2026-11-13T10:00:00Z","title":"Refunds"},{"session":"s2","started":"2026-11-14T09:00:00Z","updated":"2026-11-14T10:00:00Z","title":"Invoices"}]}"#
        let (model, transport, _) = await make([(200, chats), (200, answered), (500, "")])
        await model.loadChats()
        try expectEqual(model.chats.map(\.title), ["Refunds", "Invoices"])
        await model.open(chat: "s1")
        try expectEqual(model.chat, "s1")
        try expectEqual(model.fresh, false)
        try expectEqual(transport.sent.map(\.path).suffix(2), ["/v1/tafs/taf-coach/chats", "/v1/tafs/taf-coach/conversation/s1"])
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "not read") }
        try expectEqual(page.items.count, 3)
        // A list read that fails keeps the one read before.
        await model.loadChats()
        try expectEqual(model.chats.count, 2)
    }),
    Test("a taf's chat is one model for the session: its box and tray stay when another conversation opens, and go at sign-out (sources)") {
        // The owner, on 1.3.7's iPad: typed in a taf's chat, opened another, came back to an empty box. The Mac made a new
        // model on each open, so its box went the same way.
        let window = try String(contentsOf: URL(fileURLWithPath: "Sources/App/shell/SignedInView.swift"), encoding: .utf8)
        try expect(window.contains("let chat = tafChats[id] ?? CoachModel(cloud: cloud, taf: Coach(id: id, name: taf.name), streamer: streamer)"),
                   "a taf's page opens its own chat again, not a new one")
        try expect(!window.contains("tafChat = CoachModel("), "never a new chat on each open")
        try expect(window.components(separatedBy: "for chat in tafChats.values { chat.signedOut() }").count - 1 == 2,
                   "both ways out of the session end every taf's chat")
    },
    Test("a file the network kept back is told apart from a refusal: only the network's goes again by itself") {
        try expect(CoachModel.isOffline(URLError(.notConnectedToInternet)), "no network")
        try expect(CoachModel.isOffline(URLError(.networkConnectionLost)), "the network went")
        try expect(!CoachModel.isOffline(URLError(.badServerResponse)), "an answer that doesn't read isn't the network")
        try expect(!CoachModel.isOffline(FileProblem(message: "No.")), "a refusal is no network failure")
    },
    Test("a refused card answer shows tafs cloud's own words, for every refusal it words: a Start with no plan, then on a device that only views", awaiting: { @MainActor in
        // With no plan, a tap on Start read the card again and said nothing (only KIFF's rows refusals were shown).
        let start = #"""
        {"working":false,"items":[
          {"type":"card","card":{"key":"s1#go","session":"s1","at":"2026-12-22T18:00:00Z","component":{"id":"go","type":"confirm","title":"Start Bo?","text":"Version 1. Once you start it, its work is real.","options":[{"value":"start:abc","label":"Start"},{"value":"later","label":"Not now"}],"waits":"owner"}}}
        ]}
        """#
        let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, start),
                                          (409, #"{"error":"no_plan","code":"no_plan","words":"Choose a plan to start it."}"#), (200, start),
                                          (403, #"{"error":"view_only","code":"view_only","words":"This device can only view. Start it on your phone."}"#),
                                          (200, start), (200, start)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)),
                               sleep: { _ in })
        await model.load()
        guard case .loaded(_, let page) = model.state,
              let card = page.items.compactMap({ if case .card(let card, _) = $0 { return card } else { return nil } }).first,
              let go = card.options.first else { throw Failure(description: "no Start card") }
        await model.answer(card, with: go)
        try expectEqual(model.notAnswered[card.key], "Choose a plan to start it.")
        await model.answer(card, with: go)
        try expectEqual(model.notAnswered[card.key], "This device can only view. Start it on your phone.")
    }),
]
