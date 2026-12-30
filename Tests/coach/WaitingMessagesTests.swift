import Foundation

// Messages written with no internet (design/no-internet-mockup, approved 23 December): they wait in the chat, go by
// themselves once it's back, as one message in the order written, and Don't send gives them back. Windows' rule, ported.

private func m(_ id: String, _ text: String, files: Int = 0) -> WaitingMessage {
    WaitingMessage(id: id, text: text, files: (0..<files).map { WaitingFile(name: "\(id)-\($0).jpg") })
}

let coachWaitingMessagesTests: [Test] = [
    Test("what waits goes as one message, in the order written, under the first one's id") {
        let next = WaitingSend.next([m("a", "Hello"), m("b", "and the parcel"), m("c", "  ")], limit: 100, tried: nil)
        try expectEqual(next?.message.id, "a")
        try expectEqual(next?.message.text, "Hello\nand the parcel")
        try expectEqual(next?.count, 3)
        try expect(WaitingSend.next([], limit: 100, tried: nil) == nil, "nothing waits")
    },

    Test("one joins the next only while it fits: the text's limit and the files a message takes") {
        let long = WaitingSend.next([m("a", "12345"), m("b", "67890")], limit: 8, tried: nil)
        try expectEqual(long?.count, 1)
        try expectEqual(long?.message.text, "12345")
        let files = WaitingSend.next([m("a", "one", files: 3), m("b", "two", files: 3)], limit: 100, tried: nil, perMessage: 5)
        try expectEqual(files?.count, 1)
        try expectEqual(files?.message.files.count, 3)
        let both = WaitingSend.next([m("a", "", files: 2), m("b", "two", files: 2)], limit: 100, tried: nil, perMessage: 5)
        try expectEqual(both?.message.text, "two")
        try expectEqual(both?.message.files.count, 4)
    },

    Test("one that was tried goes again as it was, never joined with another") {
        let next = WaitingSend.next([m("a", "Hello"), m("b", "more")], limit: 100, tried: "a")
        try expectEqual(next?.count, 1)
        try expectEqual(next?.message.text, "Hello")
    },

    Test("a box takes the whole in place of what it joined, so lost on the way it goes again as it was") {
        var box = WaitingBox()
        box.wait(m("a", "Hello"))
        box.wait(m("b", "more"))
        let first = box.take(limit: 100)
        try expectEqual(first?.text, "Hello\nmore")
        try expectEqual(box.waiting.map(\.id), ["a"])
        try expect(box.take(limit: 100) == nil, "one on its way at a time")
        box.wait(m("c", "after"))
        box.lost("a")
        let again = box.take(limit: 100)
        try expectEqual(again?.id, "a")
        try expectEqual(again?.text, "Hello\nmore")
        box.went("a")
        try expectEqual(box.waiting.map(\.id), ["c"])
        try expectEqual(box.tried, nil)
        try expectEqual(box.take(limit: 100)?.text, "after")
    },

    Test("Don't send gives the message back whole, but not while it's on its way") {
        var box = WaitingBox()
        box.wait(m("a", "Hello", files: 1))
        box.wait(m("b", "more"))
        let back = box.dontSend("b")
        try expectEqual(back?.text, "more")
        try expectEqual(box.waiting.map(\.id), ["a"])
        _ = box.take(limit: 100)
        try expect(box.dontSend("a") == nil, "on its way: it may land")
        box.lost("a")
        try expectEqual(box.dontSend("a")?.files.count, 1)
        try expect(box.dontSend("x") == nil, "not there")
    },

    Test("a message on its way when the internet went waits first, tried, and goes as it was") {
        var box = WaitingBox()
        box.wait(m("b", "later"))
        box.waitAgain(m("a", "sent before"))
        try expectEqual(box.waiting.map(\.id), ["a", "b"])
        let next = box.take(limit: 100)
        try expectEqual(next?.text, "sent before")
    },

    Test("a file that can never go up keeps its message from going as written; one that waits for the network doesn't") {
        var stuck = m("a", "photo", files: 1)
        stuck.files[0].why = "Too large"
        stuck.files[0].canRetry = false
        try expect(stuck.stuck != nil, "stuck")
        var later = m("b", "photo", files: 1)
        later.files[0].why = "No internet"
        try expect(later.stuck == nil, "waits for the network")
        try expect(!later.filesUp, "not up yet")
        later.files[0].ready = "f_1"
        try expectEqual(later.fileIDs, ["f_1"])
        try expect(later.filesUp, "up")
    },
]
