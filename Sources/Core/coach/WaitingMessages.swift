import Foundation

/// A message written with no internet (design/no-internet-mockup, approved 23 December): in the chat, plainly not sent yet,
/// until the internet is back and it goes by itself, or Don't send puts its words back in the box. It has its id from the
/// start, so however often it's tried it's one message. As Windows' `WaitingMessage` and the iPad's.
struct WaitingMessage: Equatable {
    let id: String
    var text: String
    /// Its files as picked: each goes up once the internet is back, before the message goes.
    var files: [WaitingFile] = []
}

/// A file of a waiting message: uploaded (`ready`, its id at tafs cloud) once the internet is back, or not yet.
struct WaitingFile: Equatable {
    let name: String
    var ready: String?
    /// Why it can't go up, in words the person reads; nil while it waits or once it's up.
    var why: String?
    /// Whether it may be tried again (no internet, a timeout); false for a file refused for what it is.
    var canRetry = true
}

extension WaitingMessage {
    /// A file of its that can never go up: the message can't go as the person wrote it.
    var stuck: WaitingFile? { files.first { $0.ready == nil && $0.why != nil && !$0.canRetry } }
    /// Every file is up, so the message can go.
    var filesUp: Bool { files.allSatisfy { $0.ready != nil } }
    /// The ids of its files that are up, in the order picked.
    var fileIDs: [String] { files.compactMap(\.ready) }
}

/// What waits in one conversation goes as one message, in the order it was written.
enum WaitingSend {
    /// The next message to go: the first that waits, with those after it that fit beside it, under the first one's id. A run
    /// at work takes what's written meanwhile another way, so two are never sent one behind the other. One that was tried
    /// before (`tried`) goes as it was, since tafs cloud may have it under its id.
    static func next(_ waiting: [WaitingMessage], limit: Int, tried: String?, perMessage: Int = FilePrep.perMessage)
        -> (message: WaitingMessage, count: Int)? {
        guard var whole = waiting.first else { return nil }
        if whole.id == tried { return (whole, 1) }
        var count = 1
        for then in waiting.dropFirst() {
            let blank = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let text = blank(whole.text) ? then.text : blank(then.text) ? whole.text : whole.text + "\n" + then.text
            guard text.count <= limit, whole.files.count + then.files.count <= perMessage else { break }
            whole.text = text
            whole.files += then.files
            count += 1
        }
        return (whole, count)
    }
}

/// One chat's messages that wait for the internet, in the order written (Windows' `ChatBox.Waiting`).
struct WaitingBox: Equatable {
    private(set) var waiting: [WaitingMessage] = []
    /// The one that was tried, and may have reached tafs cloud: it goes again as it was, never joined with another.
    private(set) var tried: String?
    /// The one on its way now: Don't send can't take it back.
    private(set) var onItsWay: String?

    /// A message written with no internet joins the end.
    mutating func wait(_ message: WaitingMessage) { waiting.append(message) }

    /// A message that was on its way when the internet went, under the id it was sent under: it may have landed, so it goes
    /// first, again as it was.
    mutating func waitAgain(_ message: WaitingMessage) {
        waiting.insert(message, at: 0)
        tried = message.id
    }

    /// Don't send: the message leaves, whole, so its words go back in the box and its files in the tray. Not while it's on
    /// its way; nil then, or when it isn't there.
    mutating func dontSend(_ id: String) -> WaitingMessage? {
        guard id != onItsWay, let at = waiting.firstIndex(where: { $0.id == id }) else { return nil }
        return waiting.remove(at: at)
    }

    /// The next to go, now that the internet is back: from here it's the one that waits, in place of the messages it was
    /// joined from, so lost on the way it goes again as it was.
    mutating func take(limit: Int, perMessage: Int = FilePrep.perMessage) -> WaitingMessage? {
        guard onItsWay == nil, let (whole, count) = WaitingSend.next(waiting, limit: limit, tried: tried, perMessage: perMessage) else {
            return nil
        }
        waiting.replaceSubrange(0..<count, with: [whole])
        tried = whole.id
        onItsWay = whole.id
        return whole
    }

    /// It went, or tafs cloud said no to it for good: it waits no more.
    mutating func went(_ id: String) {
        waiting.removeAll { $0.id == id }
        if tried == id { tried = nil }
        if onItsWay == id { onItsWay = nil }
    }

    /// Lost on the way (the internet went, a timeout): it stays first, tried, and goes again as it was.
    mutating func lost(_ id: String) {
        if onItsWay == id { onItsWay = nil }
    }
}

/// One conversation's messages that wait for the internet, and where they go: the chat they were written in, or a new one
/// until tafs cloud names it. Kept by the box they were written from, on screen or not.
struct WaitingChat: Equatable {
    var box = WaitingBox()
    var target: ChatTarget
}

/// What came of the next message's send.
enum WaitingOutcome: Equatable {
    /// It went: into this chat, named now when it was a new one.
    case went(session: String?)
    /// Lost on the way with no internet: it waits on, first, under the same id.
    case waitsOn
    /// tafs cloud said no: it and everything after it leave the box, to be given back with why.
    case refused(why: String, given: [WaitingMessage])
}

/// How a send ended, as `WaitingSend.go` reads it.
enum WaitingSent: Equatable {
    case went(session: String?)
    /// It didn't reach tafs cloud, and there's no internet now.
    case lost
    case refused(why: String)
}

extension WaitingSend {
    /// The next message of `chat` goes now that the internet is back, joined as it can be under the first one's id, words
    /// only. A new conversation, once named, takes its later messages in that chat. Nil when nothing can go (nothing
    /// waits, or one is on its way already).
    @MainActor
    static func go(_ chat: inout WaitingChat, limit: Int, send: (ChatTarget, WaitingMessage) async -> WaitingSent) async -> WaitingOutcome? {
        guard let (message, target) = begin(&chat, limit: limit) else { return nil }
        return end(&chat, message, target: target, await send(target, message))
    }

    /// The first step of `go`, on the box itself: the next message is taken and marked on its way, so Don't send can't take
    /// it back while it goes, and what's written meanwhile joins the box behind it. Nil when nothing can go.
    static func begin(_ chat: inout WaitingChat, limit: Int) -> (message: WaitingMessage, target: ChatTarget)? {
        guard let message = chat.box.take(limit: limit) else { return nil }
        return (message, chat.target)
    }

    /// The last step of `go`, on the box as it is once the send ended, so what was written meanwhile stays.
    static func end(_ chat: inout WaitingChat, _ message: WaitingMessage, target: ChatTarget, _ sent: WaitingSent) -> WaitingOutcome {
        switch sent {
        case .went(let session):
            chat.box.went(message.id)
            if target.newChat, let session { chat.target = ChatTarget(session: session, newChatAfterHandover: target.newChatAfterHandover) }
            return .went(session: session)
        case .lost:
            chat.box.lost(message.id)
            return .waitsOn
        case .refused(let why):
            var given: [WaitingMessage] = []
            for m in chat.box.waiting {
                given.append(m)
                chat.box.went(m.id)
            }
            return .refused(why: why, given: given)
        }
    }
}

/// What a waiting message's bubble says, and whether it offers Don't send: the one on its way can't be called back, so it
/// says it's sending and offers none; any other says it waits, with Don't send.
struct WaitingShown: Equatable {
    let label: String
    let dontSend: Bool
}

extension WaitingBox {
    func shown(_ id: String) -> WaitingShown {
        id == onItsWay ? WaitingShown(label: "common.sending", dontSend: false) : WaitingShown(label: "chat.queued.waiting", dontSend: true)
    }
}
